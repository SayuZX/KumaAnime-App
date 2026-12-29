import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/features/chat/controllers/peer_profile.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userIdentity.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/friendActions.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

part 'friendRow.dart';

enum _Tab { friends, requests, add }

class AndroidFriendsPage extends StatefulWidget {
  const AndroidFriendsPage({
    super.key,
    this.showRequests = false,
    this.showAdd = false,
  });
  final bool showRequests;
  final bool showAdd;

  @override
  State<AndroidFriendsPage> createState() => _AndroidFriendsPageState();
}

class _AndroidFriendsPageState extends State<AndroidFriendsPage> {
  late _Tab _tab = widget.showAdd
      ? _Tab.add
      : widget.showRequests
      ? _Tab.requests
      : _Tab.friends;
  bool _sent = false;
  final _search = TextEditingController();
  String _query = '';
  List<String> _recent = const [];
  String? _owner;
  final _social = SocialService.instance;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_bind);
    _bind();
  }

  void _bind() {
    final owner = _social.memberUid;
    if (_owner == owner) return;
    _search.clear();
    setState(() {
      _owner = owner;
      _query = '';
      _recent = const [];
    });
    if (owner != null) _history();
  }

  Future<void> _history({String? add, bool clear = false}) async {
    final owner = _owner;
    if (owner == null) return;
    try {
      final recent = await _social.recentFriendSearches(
        owner,
        add: add,
        clear: clear,
      );
      if (mounted && _owner == owner) setState(() => _recent = recent);
    } on Exception catch (error) {
      Logs.app.log(
        '[FRIENDS] Search history unavailable: ${error.runtimeType}',
      );
      if (mounted && clear)
        AppNotification.error(AppLocalizations.of(context).friendsActionFailed);
    }
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_bind);
    _search.dispose();
    super.dispose();
  }

  void _select(_Tab tab) {
    FocusScope.of(context).unfocus();
    setState(() {
      _tab = tab;
      _query = _search.text.trim();
    });
  }

  void _submit(String text) {
    FocusScope.of(context).unfocus();
    _search.text = text;
    _search.selection = TextSelection.collapsed(offset: text.length);
    setState(() => _query = text.trim());
    if (_query.isNotEmpty) _history(add: _query);
  }

  Widget _header(AppLocalizations loc) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      FluentSegmented<_Tab>(
        margin: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
        values: _Tab.values,
        selected: _tab,
        labelOf: (tab) => switch (tab) {
          _Tab.friends => loc.friendsTab,
          _Tab.requests => loc.friendsRequestsTab,
          _Tab.add => loc.friendsAddTab,
        },
        onChanged: _select,
      ),
      if (_tab == _Tab.requests)
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            children: [
              for (final sent in [false, true])
                FluentChip(
                  icon: sent ? AppIcons.arrowUpRight01 : AppIcons.arrowDown01,
                  label: sent ? loc.friendsOutgoing : loc.friendsIncoming,
                  selected: _sent == sent,
                  onTap: () => setState(() => _sent = sent),
                ),
            ],
          ),
        ),
      if (_tab == _Tab.add) ...[
        AppSearchField(
          margin: const EdgeInsets.only(bottom: AppSpacing.md),
          hint: loc.friendsSearchHint,
          controller: _search,
          debounce: const Duration(milliseconds: 420),
          onSubmitted: _submit,
          onChanged: (q) {
            if (q.trim() != _query) setState(() => _query = q.trim());
          },
        ),
        if (_query.isEmpty) ...[
          if (_recent.isNotEmpty) ...[
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.friendsRecent,
                    style: AppTypography.bodyStrong,
                  ),
                ),
                AppIconButton(
                  icon: AppIcons.delete02,
                  tooltip: loc.stgClear,
                  onPressed: () => _history(clear: true),
                ),
              ],
            ),
            Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              children: [
                for (final term in _recent)
                  FluentChip(
                    label: term,
                    icon: AppIcons.clock01,
                    onTap: () => _submit(term),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
          ],
          Text(loc.friendsSuggestions, style: AppTypography.bodyStrong),
          const SizedBox(height: AppSpacing.sm),
        ],
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final owner = _owner;
    final status = switch (_tab) {
      _Tab.friends => 'accepted',
      _Tab.requests => _sent ? 'outgoing' : 'incoming',
      _Tab.add => '',
    };
    return Scaffold(
      backgroundColor: context.appColors.background,
      appBar: FluentAppBar(
        title: loc.friendsTitle,
        actions: [
          if (owner != null)
            AppIconButton(
              tooltip: loc.friendsBlocked,
              icon: AppIcons.userBlock01,
              onPressed: () => showBlockedAccounts(context),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: owner == null
                ? ListView(
                    children: [
                      _Notice(
                        text: loc.friendsSignIn,
                        icon: AppIcons.userLock01,
                      ),
                    ],
                  )
                : _Feed(
                    key: ValueKey(owner),
                    owner: owner,
                    header: _header(loc),
                    status: status,
                    query: _query,
                    onAdd: () => _select(_Tab.add),
                    onPreview: _tab == _Tab.add && _query.isNotEmpty
                        ? () => _history(add: _query)
                        : null,
                  ),
          ),
        ),
      ),
    );
  }
}

Future<void> showBlockedAccounts(BuildContext context) async {
  final uid = SocialService.instance.memberUid;
  if (uid != null) {
    await _friendSheet(
      context,
      uid,
      AppLocalizations.of(context).friendsBlocked,
    );
  }
}

Future<void> showMutualFriends(BuildContext context, String peer) async {
  final owner = SocialService.instance.memberUid;
  if (owner == null || owner == peer) return;
  await _friendSheet(
    context,
    owner,
    AppLocalizations.of(context).friendsMutual,
    peer: peer,
  );
}

Future<void> _friendSheet(
  BuildContext context,
  String owner,
  String title, {
  String? peer,
}) async {
  await AppBottomSheet.show<void>(
    context,
    title: title,
    scrollable: false,
    heightFactor: .78,
    padding: EdgeInsets.zero,
    child: _Feed(
      owner: owner,
      status: peer == null ? 'blocked' : '',
      peer: peer,
    ),
  );
}

class _Feed extends StatefulWidget {
  const _Feed({
    super.key,
    required this.owner,
    required this.status,
    this.header,
    this.query = '',
    this.peer,
    this.onAdd,
    this.onPreview,
  });

  final String owner, status, query;
  final String? peer;
  final Widget? header;
  final VoidCallback? onAdd, onPreview;

  FriendDiscovery? get mode => status.isNotEmpty
      ? null
      : peer != null
      ? FriendDiscovery.mutual
      : query.isEmpty
      ? FriendDiscovery.suggest
      : FriendDiscovery.search;

  @override
  State<_Feed> createState() => _FeedState();
}

class _FeedState extends State<_Feed> {
  static const _pageSize = 20;
  final _social = SocialService.instance;
  final _scroll = ScrollController();
  StreamSubscription<FriendWindow>? _subscription;
  Timer? _offline;
  bool _cached = false;
  final _items = <FriendEntry>[];
  final _seen = <String>{};
  Map<String, dynamic>? _cursor;
  int _limit = _pageSize;
  int _revision = 0;
  bool _busy = false;
  bool _more = false;
  Object? _error;

  @override
  void initState() {
    super.initState();
    if (widget.header == null) _social.profileNotifier.addListener(_checkOwner);
    _load();
  }

  void _checkOwner() {
    if (_social.memberUid == widget.owner) return;
    _offline?.cancel();
    _subscription?.cancel();
    setState(() {
      _items.clear();
      _busy = false;
      _more = false;
      _error = null;
    });
  }

  @override
  void didUpdateWidget(_Feed oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.status == oldWidget.status &&
        widget.peer == oldWidget.peer &&
        (widget.mode == null || widget.query == oldWidget.query))
      return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    _load();
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_checkOwner);
    _offline?.cancel();
    _subscription?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool append = false}) async {
    if (append && _busy) return;
    final revision = ++_revision;
    final mode = widget.mode;
    bool current() =>
        mounted && revision == _revision && widget.owner == _social.memberUid;
    if (!current()) return;
    _offline?.cancel();
    setState(() {
      _cached = false;
      _error = null;
      _busy = true;
      if (!append) {
        _items.clear();
        _seen.clear();
        _cursor = null;
        _more = false;
        _limit = _pageSize;
      }
    });
    _subscription?.cancel();
    _subscription = null;
    void failed(Object error) {
      if (!current()) return;
      _offline?.cancel();
      setState(() {
        _error = error;
        _busy = false;
      });
    }

    if (mode == null) {
      // A growing live window avoids skipped or duplicated entries when
      // requests change while the user is reading an older page.
      final limit = append ? _limit + _pageSize : _limit;
      _subscription = _social
          .watchFriends(status: widget.status, limit: limit + 1)
          .listen((window) {
            if (!current()) return;
            _offline?.cancel();
            if (window.cached) {
              _offline = Timer(const Duration(seconds: 4), () {
                if (current())
                  setState(() {
                    _cached = true;
                    _busy = false;
                  });
              });
              if (window.items.isEmpty || append) return;
            }
            setState(() {
              _cached = false;
              _limit = limit;
              _items
                ..clear()
                ..addAll(window.items.take(limit));
              _more = window.items.length > limit;
              _busy = false;
              _error = null;
            });
          }, onError: failed);
      return;
    }
    try {
      // Block and mutual filtering can empty an entire cursor window. Skip
      // sparse pages without issuing an unbounded run of automatic reads.
      for (var page = 0; page < 3; page++) {
        final result = await _social.discoverFriends(
          owner: widget.owner,
          mode: mode,
          query: mode == FriendDiscovery.search ? widget.query : null,
          peer: widget.peer,
          after: _cursor,
        );
        if (!current()) return;
        _cursor = result.next;
        if (result.items.isEmpty && _cursor != null && page < 2) continue;
        setState(() {
          for (final entry in result.items) {
            if (_seen.add(entry.uid)) _items.add(entry);
          }
          _more = _cursor != null;
          _busy = false;
        });
        break;
      }
    } on Exception catch (error) {
      failed(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (widget.owner != _social.memberUid) {
      return _Notice(text: loc.friendsSignIn, icon: AppIcons.userLock01);
    }
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final empty = switch (widget.status) {
      'accepted' => loc.friendsEmpty,
      'blocked' => loc.friendsBlockedEmpty,
      'incoming' || 'outgoing' => loc.friendsRequestsEmpty,
      _ when widget.peer != null => loc.friendsMutualEmpty,
      _ when widget.query.isEmpty => loc.friendsSearchPrompt,
      _ => loc.friendsSearchEmpty,
    };
    return CustomScrollView(
      controller: _scroll,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, AppSpacing.xxxl),
          sliver: SliverMainAxisGroup(
            slivers: [
              if (widget.header != null)
                SliverToBoxAdapter(child: widget.header),
              SliverList.builder(
                key: ValueKey((
                  widget.status,
                  widget.mode,
                  widget.query,
                  widget.peer,
                )),
                itemCount: _items.length,
                itemBuilder: (context, index) {
                  final entry = _items[index];
                  return FriendRow(
                    key: ValueKey(entry.uid),
                    entry: entry,
                    owner: widget.owner,
                    onPreview: widget.onPreview,
                    discovery: widget.mode,
                    onHidden: () {
                      if (mounted) setState(() => _items.remove(entry));
                    },
                  );
                },
              ),
              SliverToBoxAdapter(
                child: switch ((_busy, _error, _more)) {
                  (true, _, _) when _items.isEmpty => const _Skeleton(),
                  (true, _, _) => const Center(child: AppLoading(size: 24)),
                  (_, final error?, _) => _Notice(
                    text: friendshipFailure(loc, error),
                    icon: AppIcons.refresh,
                    label: loc.retry,
                    onTap: () =>
                        _load(append: _items.isNotEmpty || _cursor != null),
                  ),
                  _ when _cached => _Notice(
                    text: _items.isEmpty
                        ? loc.stateOffline
                        : loc.stateOfflineCacheAlert,
                    icon: AppIcons.refresh,
                    label: loc.retry,
                    onTap: _load,
                  ),
                  (_, _, true) => AppButton.subtle(
                    label: loc.loadMore,
                    icon: AppIcons.arrowDown01,
                    onPressed: () => _load(append: true),
                  ),
                  _ when _items.isEmpty => _Notice(
                    text: empty,
                    label: widget.status == 'accepted' ? loc.friendsAdd : null,
                    onTap: widget.onAdd,
                  ),
                  _ => const SizedBox.shrink(),
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.text,
    this.icon = AppIcons.userMultiple,
    this.label,
    this.onTap,
  });
  final String text;
  final Object icon;
  final String? label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(AppSpacing.xxl),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        AppIcon(
          icon,
          size: AppIconSize.illustration,
          color: context.appColors.textSub,
        ),
        const SizedBox(height: AppSpacing.md),
        Text(text, textAlign: TextAlign.center, style: AppTypography.bodySub),
        if (label != null) ...[
          const SizedBox(height: AppSpacing.md),
          AppButton.secondary(label: label!, onPressed: onTap),
        ],
      ],
    ),
  );
}

class _Skeleton extends StatelessWidget {
  const _Skeleton();

  @override
  Widget build(BuildContext context) => KumaShimmer(
    child: Column(
      children: [
        for (var i = 0; i < 5; i++)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: AppSpacing.md),
            child: Row(
              children: [
                ShimmerCircle(size: 44),
                SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FractionallySizedBox(
                        widthFactor: .68,
                        child: ShimmerBox(height: 14),
                      ),
                      SizedBox(height: AppSpacing.sm),
                      FractionallySizedBox(
                        widthFactor: .42,
                        child: ShimmerBox(height: 10),
                      ),
                    ],
                  ),
                ),
                ShimmerCircle(size: 36),
              ],
            ),
          ),
      ],
    ),
  );
}
