import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/progression/progression_repository.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

export 'package:kumaanime/core/ui/ui.dart';
export 'package:kumaanime/l10n/generated/app_localizations.dart';

typedef ProfileData = Map<String, dynamic>;

enum ProfileTab { overview, board, wishlist, friends, groups, media }

class ProfileRepository {
  // The account stream reconciles other devices. Invalidate open surfaces on
  // this device as soon as the write is acknowledged, even if live is offline.
  static final _changes =
      StreamController<({String uid, String action, String? post})>.broadcast();
  static final _random = Random.secure();
  static String draftId() {
    const alphabet = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
    return String.fromCharCodes(Iterable.generate(
      20, (_) => alphabet.codeUnitAt(_random.nextInt(alphabet.length)),
    ));
  }

  ProfileRepository(this.uid) : viewer = SocialService.instance.memberUid;
  final String uid;
  final String? viewer;
  bool get self => viewer == uid;
  ProgressionRepository? get progression =>
      current && viewer != null && SocialService.instance.memberUid == viewer
          ? ProgressionRepository(viewer!)
          : null;
  bool get current =>
      viewer != null && viewer == SocialService.instance.memberUid;

  Future<ProfileData> call(String action, [ProfileData data = const {}]) async {
    if (!current)
      throw const NovaMemberException('unauthenticated', 'account_changed');
    final result = await SocialService.instance.callAsMember(
      viewer!,
      'socialProfile',
      {...data, 'uid': uid, 'action': action},
    );
    if (action == 'access' &&
        (result['boardPrivacy'] is! bool ||
            result['wishlistPrivacy'] is! bool)) {
      throw _invalidProfileResponse;
    }
    return result;
  }

  Future<bool> save(
    BuildContext context,
    String action,
    ProfileData data, {
    ValueChanged<String>? onFailure,
  }) async {
    try {
      final result = await call(action, data);
      if (!current) return false;
      if (action == 'savePost' || action == 'saveWish') {
        if (result['id'] is! String ||
            (result['id'] as String).isEmpty ||
            (data['id'] != null && result['id'] != data['id']) ||
            result['version'] is! int ||
            result['version'] != (data['version'] as int? ?? 0) + 1) {
          throw _invalidProfileResponse;
        }
      } else if (action == 'comment') {
        if (result['id'] is! String || result['id'] != data['clientCommentId']) {
          throw _invalidProfileResponse;
        }
      } else if (result['ok'] != true) {
        throw _invalidProfileResponse;
      }
      if (action != 'reportPost' && action != 'reportComment') {
        _changes.add((uid: uid, action: action, post: data['id'] as String?));
      }
      return true;
    } on Exception catch (error) {
      _recordFailure(action, error);
      if (context.mounted && current) {
        final message = profileFailure(context, error);
        if (onFailure != null) {
          onFailure(message);
        } else {
          AppNotification.error(message);
        }
      }
      return false;
    }
  }
}

const _invalidProfileResponse = NovaMemberException(
  'internal',
  'invalid_response',
);

String? _failureCode(Object? error) => switch (error) {
  NovaMemberException(:final code) || FirebaseException(:final code) => code,
  FormatException(message: 'account_changed') => 'unauthenticated',
  _ => null,
};

void _recordFailure(String action, Object error) {
  final code = error is NovaMemberException ? error.code : error.runtimeType;
  Logs.app.log('[SOCIAL] profile $action failed: $code');
}

String profileReadFailure(BuildContext context, Object? error) {
  final loc = AppLocalizations.of(context);
  return switch (error) {
    NovaMemberException(code: 'permission-denied') ||
    FirebaseException(code: 'permission-denied') => loc.spHidden,
    NovaMemberException(code: 'unauthenticated') ||
    FirebaseException(code: 'unauthenticated') ||
    FormatException(message: 'account_changed') => loc.ahSignInAgain,
    NovaMemberException(code: 'not-found', message: final message)
        when message != 'unknown_endpoint' => loc.spUnavailable,
    null => loc.spLoadFailed,
    _ => novaErrorText(loc, error, fallback: loc.spLoadFailed),
  };
}

String profileFailure(BuildContext context, Object? error) {
  final loc = AppLocalizations.of(context);
  return switch (error) {
    NovaMemberException(code: 'already-exists') => loc.spDuplicate,
    NovaMemberException(code: 'aborted') => loc.spStale,
    FormatException(message: 'account_changed') => loc.ahSignInAgain,
    null => loc.ncActionFailed,
    _ => novaErrorText(loc, error, fallback: loc.ncActionFailed),
  };
}

String privacyText(AppLocalizations loc, String privacy) => switch (privacy) {
  'public' => loc.ncVisibilityPublic,
  'friends' => loc.spOnlyFriends,
  _ => loc.ncVisibilityPrivate,
};

/// Modal routes outlive the account page. Drop private drafts and attachment
/// previews immediately when their originating session stops being current.
class ProfileSession extends StatelessWidget {
  const ProfileSession({super.key, required this.repo, required this.child});
  final ProfileRepository repo;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: SocialService.instance.profileNotifier,
    child: child,
    builder: (context, _, child) => repo.current
        ? child!
        : Material(
            child: SafeArea(
              child: NovaFeedback(
                message: AppLocalizations.of(context).ahSignInAgain,
                icon: AppIcons.lock,
                actionLabel: MaterialLocalizations.of(context).closeButtonLabel,
                onAction: () => Navigator.pop(context),
              ),
            ),
          ),
  );
}

class PrivacyPicker extends StatelessWidget {
  const PrivacyPicker({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: AppIcon(
        value == 'public'
            ? AppIcons.globe
            : value == 'friends'
            ? AppIcons.userGroup
            : AppIcons.lock,
      ),
      title: Text(loc.spVisibility),
      subtitle: Text(privacyText(loc, value)),
      trailing: const AppIcon(AppIcons.arrowDown01),
      onTap: () async {
        final choice = await AppBottomSheet.choose(
          context,
          title: loc.spVisibility,
          choices: {
            for (final p in const ['public', 'friends', 'private'])
              p: privacyText(loc, p),
          },
          selected: value,
        );
        if (context.mounted && choice != null) onChanged(choice);
      },
    );
  }
}

Future<bool> confirmProfileDelete(BuildContext context) {
  final loc = AppLocalizations.of(context);
  return AppDialog.confirm(
    context,
    title: loc.spRemove,
    confirmLabel: loc.msgDelete,
    danger: true,
  );
}

bool _validShare(Object? value) {
  if (value is! ProfileData ||
      value['title'] is! String ||
      value['poster'] is! String ||
      value['source'] is! String ||
      value['url'] is! String)
    return false;
  final ref = value['ref'];
  if (ref is! String || ref.isEmpty) return false;
  return switch (value['type']) {
    'anime' => (int.tryParse(ref) ?? 0) > 0,
    'movie' || 'series' || 'music' || 'nova' => true,
    _ => false,
  };
}

bool _validItem(String action, ProfileData item) {
  final id = item['id'];
  if (id is! String || id.isEmpty) return false;
  if (action == 'mutual') return true;
  if (action == 'board' || action == 'comments') {
    final ms = item['createdAt'];
    if (ms is! int ||
        ms < 0 ||
        ms > 8640000000000000 ||
        item['body'] is! String)
      return false;
    if (action == 'comments') {
      return item['uid'] is String && item['parent'] is String;
    }
  }
  if (!const {'public', 'private', 'friends'}.contains(item['privacy']) ||
      item['version'] is! int)
    return false;
  if (action == 'wishlist') {
    final progress = item['progress'], total = item['total'];
    return _validShare(item['shared']) &&
        item['collection'] is String &&
        item['favorite'] is bool &&
        (item['watchStatus'] == null || item['watchStatus'] is String) &&
        progress is int &&
        total is int &&
        total >= 0 &&
        total <= 100000 &&
        progress >= 0 &&
        progress <= (total == 0 ? 100000 : total);
  }
  final media = item['media'];
  return item['pinned'] is bool &&
      item['reacted'] is bool &&
      item['reactionCount'] is int &&
      item['commentCount'] is int &&
      (item['shared'] == null || _validShare(item['shared'])) &&
      (media == null ||
          media is ProfileData &&
              (media['kind'] == 'image' || media['kind'] == 'video') &&
              media['url'] is String);
}

/// A new revision invalidates every previously fetched cursor, including pages
/// with content the viewer may no longer see. Ignore late replies on tab changes.
class ProfileFeed extends StatefulWidget {
  const ProfileFeed({
    super.key,
    required this.repo,
    required this.action,
    required this.revision,
    this.query = const {},
    required this.builder,
    this.fetchAll = false,
    this.restricted,
  });
  final Widget Function(Widget feedback)? restricted;
  final ProfileRepository repo;
  final String action;
  final Object? revision;
  final ProfileData query;
  final bool fetchAll;
  final Widget Function(
    BuildContext,
    List<ProfileData>,
    Widget? footer,
    VoidCallback refresh,
  )
  builder;

  @override
  State<ProfileFeed> createState() => _ProfileFeedState();
}

class _ProfileFeedState extends State<ProfileFeed> {
  int _generation = 0;
  final _items = <String, ProfileData>{};
  Object? _next, _error;
  bool _loading = false;
  bool _enabled = false;
  bool _accountCurrent = false;
  Object? _socialRevision;
  bool get _dependsOnFriends => !widget.repo.self &&
      (widget.action == 'mutual' || widget.action == 'comments');
  final _cursors = <String>{};
  late final StreamSubscription<Object> _changes;

  @override
  void initState() {
    super.initState();
    _accountCurrent = widget.repo.current;
    if (_dependsOnFriends) _socialRevision = SocialService.instance.socialRevision;
    SocialService.instance.profileNotifier.addListener(_onAccount);
    _changes = ProfileRepository._changes.stream.listen((event) {
      if (!_enabled || !widget.repo.current || event.uid != widget.repo.uid)
        return;
      final affected = switch (widget.action) {
        'wishlist' =>
          event.action == 'saveWish' || event.action == 'deleteWish',
        'board' => event.action != 'saveWish' && event.action != 'deleteWish',
        'comments' =>
          event.post == widget.query['id'] &&
              const {
                'comment',
                'deleteComment',
                'deletePost',
                'savePost',
              }.contains(event.action),
        _ => false,
      };
      if (affected) _refresh();
    });
  }

  void _onAccount() {
    final current = widget.repo.current;
    final revision = _dependsOnFriends ? SocialService.instance.socialRevision : null;
    if (_accountCurrent == current && _socialRevision == revision) return;
    _accountCurrent = current;
    _socialRevision = revision;
    if (_enabled) _refresh();
  }

  @override
  void dispose() {
    SocialService.instance.profileNotifier.removeListener(_onAccount);
    _changes.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled != _enabled) {
      _enabled = enabled;
      _refresh();
    }
  }

  @override
  void didUpdateWidget(ProfileFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    final changed = widget.repo.current != _accountCurrent;
    _accountCurrent = widget.repo.current;
    if (changed ||
        widget.revision != oldWidget.revision ||
        widget.repo.uid != oldWidget.repo.uid ||
        widget.repo.viewer != oldWidget.repo.viewer ||
        widget.action != oldWidget.action ||
        !mapEquals(widget.query, oldWidget.query)) {
      _refresh();
    } else if (widget.fetchAll &&
        !oldWidget.fetchAll &&
        !_loading &&
        _next != null) {
      _load();
    }
  }

  void _refresh({bool preserve = false}) {
    if (!mounted) return;
    _generation++;
    _cursors.clear();
    if (!preserve || !widget.repo.current) _items.clear();
    _next = _error = null;
    _loading = false;
    if (!_enabled) return;
    if (!widget.repo.current) {
      setState(
        () => _error = const NovaMemberException(
          'unauthenticated',
          'account_changed',
        ),
      );
    } else {
      _load();
    }
  }

  Future<void> _load() async {
    if (_loading || !mounted || !_enabled) return;
    final generation = _generation;
    final initialCount = _next == null ? 0 : _items.length;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      do {
        final result = await widget.repo.call(widget.action, {
          ...widget.query,
          if (_next != null) 'after': _next,
        });
        if (!mounted || generation != _generation) return;
        if (!widget.repo.current) {
          throw const NovaMemberException('unauthenticated', 'account_changed');
        }
        final rows = result['items'], next = result['next'];
        if (rows is! List) throw _invalidProfileResponse;
        final page = <String, ProfileData>{};
        for (final raw in rows) {
          final item = raw is String && widget.action == 'mutual'
              ? <String, dynamic>{'id': raw}
              : raw;
          if (item is! ProfileData ||
              !_validItem(widget.action, item) ||
              widget.query['favorite'] == true && item['favorite'] != true) {
            throw _invalidProfileResponse;
          }
          if (!widget.repo.self && item['privacy'] == 'private') {
            throw const NovaMemberException(
              'permission-denied',
              'private_item',
            );
          }
          page[item['id'] as String] = item;
        }
        if (next != null) {
          final cursorId = widget.action == 'mutual'
              ? next
              : next is List &&
                    next.length == (widget.action == 'board' ? 3 : 2)
              ? next.last
              : null;
          if (cursorId is! String ||
              cursorId.isEmpty ||
              !_cursors.add(cursorId)) {
            throw _invalidProfileResponse;
          }
        }
        if (_next == null) _items.clear();
        _items.addAll(page);
        _next = next;
      } while (_next != null &&
          (widget.fetchAll || _items.length == initialCount));
    } on Exception catch (error) {
      if (mounted && generation == _generation) {
        final failure = widget.repo.current
            ? error
            : const NovaMemberException('unauthenticated', 'account_changed');
        _error = failure;
        _recordFailure(widget.action, failure);
        if (const {
          'permission-denied',
          'unauthenticated',
          'not-found',
        }.contains(_failureCode(failure))) {
          _items.clear();
          _cursors.clear();
          _next = null;
        }
      }
    } finally {
      if (mounted && generation == _generation)
        setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    Widget? footer;
    if (_loading) {
      footer = const Padding(
        padding: AppSpacing.cardInsets,
        child: Center(child: AppLoading()),
      );
    } else if (_error != null) {
      final code = _failureCode(_error);
      final blocked = code == 'permission-denied' || code == 'unauthenticated';
      footer = NovaFeedback(
        message: widget.repo.self && code == 'permission-denied'
            ? novaErrorText(loc, _error!)
            : profileReadFailure(context, _error),
        icon: blocked ? AppIcons.lock : AppIcons.alertCircle,
        compact: true,
        error: !blocked,
        actionLabel: blocked ? null : loc.retry,
        onAction: blocked
            ? null
            : _error == _invalidProfileResponse
            ? () => _refresh(preserve: true)
            : _load,
      );
      if (blocked && widget.restricted != null)
        return widget.restricted!(footer);
    } else if (_next != null) {
      footer = AppButton.subtle(
        label: loc.loadMore,
        icon: AppIcons.arrowDown01,
        onPressed: _load,
      );
    }
    return widget.builder(
      context,
      _items.values.toList(growable: false),
      footer,
      () => _refresh(preserve: true),
    );
  }
}
