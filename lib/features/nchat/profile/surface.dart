import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';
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
  late final _tabs = _repo.self
      ? const [ProfileTab.overview, ProfileTab.board, ProfileTab.wishlist]
      : ProfileTab.values;
  late ProfileTab _tab = _tabs.contains(widget.initialTab)
      ? widget.initialTab
      : ProfileTab.overview;
  StreamSubscription<ProfileData?>? _documents;
  StreamSubscription<String>? _relationship;
  Timer? _expiry;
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
    _expiry?.cancel();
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
              final changed = _status != null && _status != status;
              setState(() {
                _access = null;
                if (changed) _doc = null;
                _status = status;
              });
              if (changed) _watchDocument();
              _permissions();
            },
            onError: (Object error) {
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
    }
    _watchDocument();
  }

  void _watchDocument() {
    _documents?.cancel();
    _documents = _social
        .watchProfileDocument(widget.uid)
        .listen(
          (data) {
            if (!mounted || !_repo.current) return;
            final changed = _doc?['socialRevision'] != data?['socialRevision'];
            setState(() {
              _doc = data;
              _failure = data == null || _status == 'error'
                  ? const FormatException()
                  : null;
            });
            if (changed && _status != null && !_repo.self && _access != null)
              _permissions();
            _expiry?.cancel();
            final until = nchatOnlineUntil(data)?.difference(DateTime.now());
            if (until != null && until > Duration.zero)
              _expiry = Timer(until, () {
                if (mounted) setState(() {});
              });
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
    final blocked =
        _status == 'blocked' || _status == 'unavailable' || _status == 'error';
    setState(() {
      _accessFailure = null;
      if (blocked) _access = const {};
    });
    if (blocked) return;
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

  String _label(AppLocalizations loc, ProfileTab tab) => switch (tab) {
    ProfileTab.overview => _repo.self ? loc.profileMain : loc.spOverview,
    ProfileTab.board => loc.profileBoard,
    ProfileTab.wishlist => loc.profileWishlist,
    ProfileTab.friends => loc.friendsMutual,
    ProfileTab.groups => loc.spGroups,
    ProfileTab.media => loc.spMedia,
  };

  Widget _section(ProfileData doc, UserProfile profile, AppLocalizations loc) {
    final access = _access;
    final revision = (doc['socialRevision'], _status);
    if (_status == 'blocked' || _status == 'unavailable') {
      return SliverToBoxAdapter(child: Text(loc.spHidden));
    }
    final required = switch (_tab) {
      ProfileTab.board => 'boardPrivacy',
      ProfileTab.wishlist => 'wishlistPrivacy',
      ProfileTab.friends || ProfileTab.groups => 'friendsPrivacy',
      _ => null,
    };
    if (required != null && access?[required] != true) {
      return SliverToBoxAdapter(
        child: access == null && _accessFailure == null
            ? const Center(child: AppLoading())
            : Text(loc.spHidden),
      );
    }
    return switch (_tab) {
      ProfileTab.overview => SliverToBoxAdapter(
        child: ProfileOverview(
          repo: _repo,
          document: doc,
          profile: profile,
          showFavorites: access?['wishlistPrivacy'] == true,
        ),
      ),
      ProfileTab.board => ProfileBoard(repo: _repo, revision: revision),
      ProfileTab.wishlist => ProfileWishlist(repo: _repo, revision: revision),
      ProfileTab.friends => ProfileMutualFriends(
        repo: _repo,
        revision: revision,
      ),
      ProfileTab.groups => ProfileMutualGroups(repo: _repo),
      ProfileTab.media => ProfileSharedMedia(repo: _repo),
    };
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    if (!_repo.current) return Center(child: Text(loc.friendsSignIn));
    return ProfileEffectOverlay.peer(
      uid: widget.uid,
      document:
          _status == null ||
              _status == 'blocked' ||
              _status == 'unavailable' ||
              _failure != null
          ? null
          : _doc,
      child: _content(context, loc),
    );
  }

  Widget _content(BuildContext context, AppLocalizations loc) {
    final doc = _doc;
    if (_failure != null)
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(loc.spUnavailable),
            AppButton.subtle(
              label: loc.retry,
              onPressed: () => setState(_listen),
            ),
          ],
        ),
      );
    if (doc == null || _status == null) {
      if (widget.heroTag == null ||
          _status == 'blocked' ||
          _status == 'unavailable')
        return const Center(child: AppLoading());
      return ListView(
        children: [
          NChatProfileHeader(
            uid: widget.uid,
            document: const {},
            heroTag: _hero,
            fallbackName: _status == null ? widget.uid : widget.fallbackName,
          ),
          const Center(child: AppLoading()),
        ],
      );
    }
    final restricted = _status == 'blocked' || _status == 'unavailable';
    final profile = UserProfile.fromMap(restricted ? null : doc);
    final colors = context.appColors;
    return DefaultTabController(
      length: _tabs.length,
      initialIndex: _tabs.indexOf(_tab),
      animationDuration: AppAnimations.disabled(context)
          ? Duration.zero
          : AppAnimations.normal,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [profileTint(context, profile), colors.background],
            stops: const [.1, .67],
          ),
        ),
        child: CustomScrollView(
          key: PageStorageKey((_repo.viewer, widget.uid, _tab)),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            SliverToBoxAdapter(
              child: NChatProfileHeader(
                uid: widget.uid,
                profile: profile,
                document: restricted ? const {} : doc,
                fallbackName: restricted ? widget.uid : widget.fallbackName,
                heroTag: _hero,
                actions: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_status != null)
                      ProfileActions(
                        repo: _repo,
                        profile: profile,
                        access: _access ?? const {},
                        status: _status!,
                        retry: () => setState(_listen),
                        onMessage: widget.onMessage,
                        avatarTag: _hero,
                      ),
                    if (_accessFailure != null)
                      AppButton.subtle(
                        label: loc.retry,
                        icon: AppIcons.refresh,
                        onPressed: _permissions,
                      ),
                    if (widget.onExpand case final expand?)
                      AppButton.subtle(
                        label: loc.ncViewMainProfile,
                        icon: AppIcons.maximize01,
                        onPressed: () => expand(_tab),
                      ),
                  ],
                ),
              ),
            ),
            SliverLayoutBuilder(
              builder: (context, constraints) => PinnedHeaderSliver(
                child: Material(
                  color: colors.background,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (constraints.scrollOffset > 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.lg,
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
                      TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        tabs: [
                          for (final tab in _tabs) Tab(text: _label(loc, tab)),
                        ],
                        onTap: (index) {
                          if (_tab != _tabs[index])
                            setState(() => _tab = _tabs[index]);
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                MediaQuery.paddingOf(context).bottom + AppSpacing.xxl,
              ),
              sliver: _section(doc, profile, loc),
            ),
          ],
        ),
      ),
    );
  }
}
