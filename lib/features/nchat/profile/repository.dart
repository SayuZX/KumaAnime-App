import 'package:flutter/foundation.dart' show mapEquals;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

export 'package:kumaanime/core/ui/ui.dart';
export 'package:kumaanime/l10n/generated/app_localizations.dart';

typedef ProfileData = Map<String, dynamic>;

enum ProfileTab { overview, board, wishlist, friends, groups, media }

class ProfileRepository {
  ProfileRepository(this.uid) : viewer = SocialService.instance.memberUid;
  final String uid;
  final String? viewer;
  bool get self => viewer == uid;
  bool get current =>
      viewer != null && viewer == SocialService.instance.memberUid;

  Future<ProfileData> call(String action, [ProfileData data = const {}]) async {
    if (!current)
      throw const NovaMemberException('unauthenticated', 'account_changed');
    return SocialService.instance.callAsMember(viewer!, 'socialProfile', {
      ...data,
      'uid': uid,
      'action': action,
    });
  }

  Future<bool> save(
    BuildContext context,
    String action,
    ProfileData data,
  ) async {
    try {
      await call(action, data);
      return current;
    } on Exception catch (error) {
      if (context.mounted && current)
        AppNotification.error(profileFailure(context, error));
      return false;
    }
  }
}

String profileFailure(BuildContext context, Object? error) {
  final loc = AppLocalizations.of(context);
  return switch (error) {
    NovaMemberException(code: 'permission-denied') => loc.spHidden,
    NovaMemberException(code: 'unauthenticated') => loc.friendsSignIn,
    NovaMemberException(code: 'already-exists') => loc.spDuplicate,
    NovaMemberException(code: 'aborted') => loc.spStale,
    NovaMemberException(code: 'resource-exhausted') => loc.friendsCooldown,
    NovaMemberException(code: 'unavailable' || 'deadline-exceeded') =>
      loc.spNoConnection,
    _ => loc.ncActionFailed,
  };
}

String privacyText(AppLocalizations loc, String privacy) => switch (privacy) {
  'public' => loc.ncVisibilityPublic,
  'friends' => loc.spOnlyFriends,
  _ => loc.ncVisibilityPrivate,
};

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
  });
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

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled != _enabled) {
      _enabled = enabled;
      if (enabled) {
        _refresh();
      } else {
        _generation++;
      }
    }
  }

  @override
  void didUpdateWidget(ProfileFeed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.revision != oldWidget.revision ||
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

  void _refresh() {
    _generation++;
    _items.clear();
    _next = _error = null;
    _loading = false;
    if (_enabled) _load();
  }

  Future<void> _load() async {
    if (_loading || !mounted) return;
    final generation = _generation;
    final initialCount = _items.length;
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
        for (final raw in result['items'] as List) {
          final item = raw is String
              ? <String, dynamic>{'id': raw}
              : ProfileData.from(raw as Map);
          _items[item['id'] as String] = item;
        }
        _next = result['next'];
      } while (_next != null &&
          (widget.fetchAll || _items.length == initialCount));
    } on Exception catch (error) {
      if (mounted && generation == _generation) {
        _error = error;
        if (error is NovaMemberException && error.code == 'permission-denied')
          _items.clear();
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
      footer = Column(
        children: [
          Text(profileFailure(context, _error)),
          if (_error is! NovaMemberException ||
              (_error as NovaMemberException).code != 'permission-denied')
            AppButton.subtle(
              label: loc.retry,
              icon: AppIcons.refresh,
              onPressed: _load,
            ),
        ],
      );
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
      _refresh,
    );
  }
}
