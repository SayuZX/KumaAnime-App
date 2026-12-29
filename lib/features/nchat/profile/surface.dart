import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileEffects.dart';

import 'actions.dart';
import 'board.dart';
import 'header.dart';
import 'mutual.dart';
import 'overview.dart';
import 'repository.dart';
import 'wishlist.dart';

class ProfileSurface extends StatefulWidget {
  const ProfileSurface({
    super.key,
    required this.uid,
    this.initialTab = ProfileTab.overview,
    this.onMessage,
    this.heroTag,
    this.onExpand,
    this.fallbackName,
  });
  final String uid;
  final String? fallbackName;
  final ProfileTab initialTab;
  final VoidCallback? onMessage;
  final Object? heroTag;
  final ValueChanged<ProfileTab>? onExpand;
  @override
  State<ProfileSurface> createState() => _ProfileSurfaceState();
}

class _ProfileSurfaceState extends State<ProfileSurface> {
  final _social = SocialService.instance;
  late final _hero = widget.heroTag ?? Object();
  late final _repo = ProfileRepository(widget.uid);
  late ProfileTab _selected = widget.initialTab;
  StreamSubscription<ProfileData?>? _documents;
  StreamSubscription<String>? _relationship;
  ProfileData? _doc, _access;
  String? _status;
  Object? _failure, _accessFailure;
  int _request = 0;
  bool _enabled = false;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_checkAccount);
    if (_repo.self) _doc = _social.accountDocument;
  }

  void _checkAccount() {
    if (!_repo.current) {
      _cancel();
      setState(() {
        _doc = null;
        _failure = const FormatException('account_changed');
        _access = null;
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (_enabled == enabled) return;
    _enabled = enabled;
    if (enabled)
      _listen();
    else
      _cancel();
  }

  void _cancel() {
    _request++;
    _documents?.cancel();
    _relationship?.cancel();
    _documents = null;
    _relationship = null;
  }

  void _listen() {
    _cancel();
    if (!_repo.current) return;
    if (!_repo.self) _doc = null;
    _status = _repo.self ? 'self' : null;
    _access = _repo.self
        ? const {'boardPrivacy': true, 'wishlistPrivacy': true}
        : null;
    _failure = _accessFailure = null;
    if (!_repo.self) {
      _relationship = _social
          .watchFriendStatus(widget.uid)
          .listen(
            (status) {
              if (!mounted || !_repo.current) return;
              if (status == _status) return;
              _documents?.cancel();
              setState(() {
                _access = null;
                _doc = null;
                _failure = null;
                _status = status;
              });
              if (!_restricted) _watchDocument();
              _permissions();
            },
            onError: (Object error) {
              _documents?.cancel();
              if (mounted)
                setState(() {
                  _request++;
                  _status = 'error';
                  _access = const {};
                  _failure = error;
                  _doc = null;
                });
            },
          );
    } else {
      _watchDocument();
    }
  }

  bool get _restricted => _status == 'blocked' || _status == 'unavailable';

  void _watchDocument() {
    _documents = _social
        .watchProfileDocument(widget.uid)
        .listen(
          (data) {
            if (!mounted || !_repo.current) return;
            final changed =
                _doc != null &&
                _doc?['socialRevision'] != data?['socialRevision'];
            setState(() {
              _doc = data;
              _failure = data == null ? const FormatException() : null;
            });
            if (changed && !_repo.self) _permissions();
          },
          onError: (Object error) {
            if (mounted)
              setState(() {
                _doc = null;
                _failure = error;
              });
          },
        );
  }

  Future<void> _permissions() async {
    final request = ++_request;
    setState(() {
      _accessFailure = null;
      _access = _restricted ? const {} : null;
    });
    if (_restricted) return;
    try {
      final access = await _repo.call('access');
      if (mounted && _repo.current && request == _request)
        setState(() => _access = access);
    } on Exception catch (error) {
      if (mounted && request == _request)
        setState(() {
          _access = null;
          _accessFailure = error;
        });
    }
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_checkAccount);
    _cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!_repo.current) return Center(child: Text(loc.friendsSignIn));
    return ProfileEffectOverlay.peer(
      uid: _restricted || _status == 'error' ? null : widget.uid,
      document: _restricted || _failure != null ? null : _doc,
      child: _content(context, loc),
    );
  }

  Widget _content(BuildContext context, AppLocalizations loc) {
    final status = _status;
    if (_failure != null) {
      return Center(
        child: SingleChildScrollView(
          padding: AppSpacing.cardInsetsRoomy,
          child: NovaFeedback(
            message: status == 'error'
                ? (loc.spRelationshipFailed)
                : _failure is FormatException
                ? loc.spUnavailable
                : profileReadFailure(context, _failure),
            icon: AppIcons.userCircle,
            error: true,
            actionLabel: loc.retry,
            onAction: () => setState(_listen),
          ),
        ),
      );
    }
    if (status == null || (!_restricted && _doc == null)) {
      if (widget.heroTag == null) return const Center(child: AppLoading());
      return ListView(
        children: [
          NChatProfileHeader(
            uid: widget.uid,
            document: const {},
            heroTag: _hero,
            fallbackName: status == null ? loc.ncProfile : widget.fallbackName,
          ),
          const Center(child: AppLoading()),
        ],
      );
    }
    final document = _doc ?? const <String, dynamic>{};
    final profile = UserProfile.fromMap(document);
    return ProfileLayout(
      repo: _repo,
      profile: profile,
      document: document,
      status: status,
      access: _access,
      accessFailure: _accessFailure,
      onRetry: _permissions,
      initialTab: _selected,
      onTabChanged: (tab) => _selected = tab,
      onExpand: widget.onExpand,
      fallbackName: widget.fallbackName,
      heroTag: _hero,
      actions: ProfileActions(
        repo: _repo,
        profile: profile,
        access: _access ?? const {},
        status: status,
        onMessage: widget.onMessage,
        avatarTag: _hero,
      ),
    );
  }
}

/// One scroll owner keeps the identity, header motion and tab selection stable
/// when access resolves, the account document updates or a feed is replaced.
class ProfileLayout extends StatefulWidget {
  const ProfileLayout({
    super.key,
    required this.repo,
    required this.profile,
    required this.document,
    required this.status,
    required this.access,
    required this.actions,
    required this.heroTag,
    this.initialTab = ProfileTab.overview,
    this.fallbackName,
    this.onExpand,
    this.onTabChanged,
    this.onRetry,
    this.accessFailure,
    this.showBack = false,
    this.accountTools,
    this.ownerRole,
    this.createdAt,
    this.onRank,
  });

  final ProfileRepository repo;
  final UserProfile profile;
  final ProfileData document;
  final ProfileData? access;
  final String status;
  final Widget actions;
  final Object heroTag;
  final ProfileTab initialTab;
  final String? fallbackName, ownerRole;
  final ValueChanged<ProfileTab>? onExpand, onTabChanged;
  final VoidCallback? onRetry, onRank;
  final Object? accessFailure;
  final bool showBack;
  final List<Widget>? accountTools;
  final DateTime? createdAt;

  @override
  State<ProfileLayout> createState() => _ProfileLayoutState();
}

class _ProfileLayoutState extends State<ProfileLayout> {
  static const _ownerTabs = [
    ProfileTab.overview,
    ProfileTab.board,
    ProfileTab.wishlist,
  ];
  final _scroll = ScrollController();
  double _headerExtent = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _select(ProfileTab tab) {
    if (tab == _tab) return;
    if (_scroll.offset > _headerExtent) {
      _scroll.jumpTo(_headerExtent);
    }
    setState(() => _tab = tab);
    widget.onTabChanged?.call(tab);
  }

  bool get _owner => widget.repo.self || widget.accountTools != null;
  List<ProfileTab> get _tabs => _owner ? _ownerTabs : ProfileTab.values;
  late ProfileTab _tab = _tabs.contains(widget.initialTab)
      ? widget.initialTab
      : ProfileTab.overview;

  String _label(AppLocalizations loc, ProfileTab tab) => switch (tab) {
    ProfileTab.overview => _owner ? loc.profileMain : loc.spOverview,
    ProfileTab.board => loc.profileBoard,
    ProfileTab.wishlist => loc.profileWishlist,
    ProfileTab.friends => loc.friendsMutual,
    ProfileTab.groups => loc.spGroups,
    ProfileTab.media => loc.spMedia,
  };

  String? get _permission => switch (_tab) {
    ProfileTab.board => 'boardPrivacy',
    ProfileTab.wishlist => 'wishlistPrivacy',
    ProfileTab.friends || ProfileTab.groups => 'friendsPrivacy',
    _ => null,
  };

  Widget _retry(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return NovaFeedback(
      compact: true,
      error: true,
      title: _permission == null
          ? (loc.spActionsUnavailable)
          : _label(loc, _tab),
      message: profileReadFailure(context, widget.accessFailure),
      actionLabel: loc.retry,
      onAction: widget.onRetry,
    );
  }

  Widget _section(BuildContext context) {
    final repo = widget.repo;
    final access = widget.access;
    final doc = widget.document;
    final permission = _permission;
    if (_owner && !repo.current && permission != null) {
      return SliverToBoxAdapter(
        child: NovaFeedback(
          message: AppLocalizations.of(context).spNoConnection,
          icon: AppIcons.alertCircle,
        ),
      );
    }
    if (permission != null && access?[permission] != true) {
      return SliverToBoxAdapter(
        child: widget.accessFailure != null
            ? _retry(context)
            : access == null
            ? const Center(child: AppLoading())
            : NovaFeedback(
                message: AppLocalizations.of(context).spHidden,
                icon: AppIcons.lock,
              ),
      );
    }
    final revision = (doc['socialRevision'], widget.status);
    return switch (_tab) {
      ProfileTab.overview => SliverList.list(
        children: [
          ProfileOverview(
            repo: repo,
            document: doc,
            profile: widget.profile,
            showFavorites: access?['wishlistPrivacy'] == true && repo.current,
            hasAccountTools: widget.accountTools != null,
            ownerRole: widget.ownerRole,
            createdAt: widget.createdAt,
            onRank: widget.onRank,
          ),
          ...?widget.accountTools,
        ],
      ),
      ProfileTab.board => ProfileBoard(repo: repo, revision: revision),
      ProfileTab.wishlist => ProfileWishlist(repo: repo, revision: revision),
      ProfileTab.friends => ProfileMutualFriends(
        repo: repo,
        revision: revision,
      ),
      ProfileTab.groups => ProfileMutualGroups(repo: repo),
      ProfileTab.media => ProfileSharedMedia(repo: repo),
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final restricted =
        widget.status == 'blocked' || widget.status == 'unavailable';
    final profile = restricted ? UserProfile() : widget.profile;
    final tabBar = restricted
        ? null
        : NovaTabBar<ProfileTab>(
            values: _tabs,
            selected: _tab,
            labelOf: (tab) => _label(loc, tab),
            onChanged: _select,
          );
    final header = Stack(
      children: [
        NChatProfileHeader(
          uid: widget.repo.uid,
          profile: profile,
          document: restricted ? const {} : widget.document,
          fallbackName: restricted ? loc.spUnavailable : widget.fallbackName,
          heroTag: widget.heroTag,
          actions: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.access == null &&
                  widget.accessFailure == null &&
                  widget.status.isEmpty)
                const SizedBox(
                  height: AppSpacing.touchTarget,
                  child: Center(child: AppLoading(size: AppIconSize.md)),
                )
              else
                widget.actions,
              if (_permission == null && widget.accessFailure != null)
                _retry(context),
              if (widget.onExpand case final expand?)
                AppButton.subtle(
                  label: loc.ncViewMainProfile,
                  icon: AppIcons.maximize01,
                  onPressed: () => expand(_tab),
                ),
            ],
          ),
        ),
        if (widget.showBack)
          PositionedDirectional(
            top: AppSpacing.sm,
            start: AppSpacing.sm,
            child: Material(
              color: colors.scrim,
              shape: const CircleBorder(),
              child: const BackButton(color: AppTokens.overlayIcon),
            ),
          ),
      ],
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            final inset = AppSpacing.gutter(width);
            return CustomScrollView(
              key: PageStorageKey((widget.repo.viewer, widget.repo.uid)),
              controller: _scroll,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                SliverLayoutBuilder(
                  builder: (context, geometry) => SliverToBoxAdapter(
                    child: TickerMode(
                      enabled: geometry.scrollOffset < width / 3 + 64,
                      child: header,
                    ),
                  ),
                ),
                if (tabBar != null)
                  SliverLayoutBuilder(
                    builder: (context, geometry) {
                      _headerExtent = geometry.precedingScrollExtent;
                      return PinnedHeaderSliver(
                        child: Material(
                          color: colors.background,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (geometry.scrollOffset > 0 &&
                                  profile.resolvedName.isNotEmpty)
                                Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: inset,
                                    vertical: AppSpacing.xs,
                                  ),
                                  child: Row(
                                    children: [
                                      FluentAvatar(
                                        name: profile.resolvedName,
                                        avatar: profile.avatar,
                                        size: 28,
                                        draftPhoto: true,
                                      ),
                                      const SizedBox(width: AppSpacing.sm),
                                      Expanded(
                                        child: Text(
                                          profile.resolvedName,
                                          style: colors.typography.bodyStrong,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              tabBar,
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    inset,
                    _tab == ProfileTab.overview ? 0 : AppSpacing.md,
                    inset,
                    MediaQuery.paddingOf(context).bottom + AppSpacing.lg,
                  ),
                  sliver: restricted
                      ? SliverToBoxAdapter(
                          child: NovaFeedback(
                            message: loc.spHidden,
                            icon: AppIcons.lock,
                          ),
                        )
                      : _section(context),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
