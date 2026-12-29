import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/monetization/adminReviewService.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/nchat/profile/actions.dart'
    show ProfileActionBar, ProfileCommand, copyProfileValue;
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/features/nchat/profile/content.dart'
    show openProfileUrl;
import 'package:kumaanime/features/settings/widgets/avatar_decoration_tile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/account/androidRankAchievementsPage.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileEffects.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';

class AndroidAccountPage extends StatefulWidget {
  const AndroidAccountPage({
    super.key,
    this.embedded = false,
    this.active = true,
  });

  final bool embedded;
  final bool active;

  @override
  State<AndroidAccountPage> createState() => _AndroidAccountPageState();
}

class _AndroidAccountPageState extends State<AndroidAccountPage> {
  String _role = '';
  String? _owner;
  late final Object _avatarTag = widget.embedded
      ? Object()
      : 'nova-home-profile';
  bool _isAdmin = false;
  final TextEditingController _noteCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    SocialService.instance.profileNotifier.addListener(_identityChanged);
    _identityChanged();
  }

  void _identityChanged() {
    final social = SocialService.instance;
    final owner = social.isReady ? social.uid : null;
    if (owner == _owner) return;
    _owner = owner;
    _noteCtrl.clear();
    _role = '';
    _isAdmin = false;
    if (owner == null) return;
    _loadRole();
    _loadNote();
    _loadAdmin();
  }

  Future<void> _loadAdmin() async {
    final uid = SocialService.instance.uid;
    final admin = await AdminReviewService.instance.isAdmin();
    if (mounted && uid == SocialService.instance.uid && admin != _isAdmin)
      setState(() => _isAdmin = admin);
  }

  @override
  void dispose() {
    SocialService.instance.profileNotifier.removeListener(_identityChanged);
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadNote() async {
    final uid = SocialService.instance.uid;
    if (uid == null) return;
    final note = await SocialService.instance.getNote(uid);
    if (mounted && uid == SocialService.instance.uid && _noteCtrl.text.isEmpty)
      _noteCtrl.text = note;
  }

  Future<void> _loadRole() async {
    final uid = SocialService.instance.uid;
    final role = await RoleGate.instance.fetchRole();
    if (!mounted || uid != SocialService.instance.uid) return;
    setState(() => _role = role);
  }

  Future<void> _afterAuthChange() async {
    _identityChanged();
    await SubscriptionAccess.instance.refresh();
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final auth = context.watch<AuthProvider?>();
    final isGuest = auth?.isAnonymous ?? true;
    final restoring = auth?.isRestoring ?? false;
    return Scaffold(
      body: ValueListenableBuilder<UserProfile>(
        valueListenable: SocialService.instance.profileNotifier,
        builder: (context, profile, _) {
          if (restoring || (!isGuest && !SocialService.instance.isReady)) {
            return SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!widget.embedded) FluentAppBar(title: loc.accountTitle),
                    const AccountPageSkeleton(),
                  ],
                ),
              ),
            );
          }
          return SafeArea(
            top: !isGuest,
            bottom: false,
            child: isGuest
                ? _guestView(loc)
                : TickerMode(
                    enabled: widget.active,
                    child: ProfileEffectOverlay(
                      uid: SocialService.instance.uid,
                      settings: profile.profileEffect,
                      active: widget.active,
                      child: _profileView(loc, profile),
                    ),
                  ),
          );
        },
      ),
    );
  }

  double get _bottomInset =>
      MediaQuery.paddingOf(context).bottom + AppSpacing.lg;

  Widget _guestView(AppLocalizations loc) {
    return CustomScrollView(
      slivers: [
        FluentLargeTitleBar(
          title: loc.accountTitle,
          showBack: !widget.embedded,
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            _contentInset,
            12,
            _contentInset,
            _bottomInset,
          ),
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              AppEntrance(index: 0, child: _guestHero(loc)),
              const SizedBox(height: AppSpacing.md),
              const AppSurface(child: AvatarDecorationTile()),
              const SizedBox(height: AppSpacing.md),
              AppButton.primary(
                label: loc.loginSubmit,
                icon: AppIcons.login03,
                expand: true,
                onPressed: () async {
                  final ok = await AndroidRoutes.push<bool>(
                    context,
                    const SessionPage(),
                  );
                  if (ok == true && mounted) await _afterAuthChange();
                },
              ),
            ]),
          ),
        ),
      ],
    );
  }

  Widget _guestHero(AppLocalizations loc) {
    return AppSurface(
      radius: AppRadius.xl,
      shadowLevel: 1,
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        children: [
          Row(
            children: [
              FluentAvatar(
                userId: context.read<AuthProvider?>()?.user?.uid,
                onProfile: true,
                avatar: '',
                name: loc.accountGuestAnonymous,
                size: 56,
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.accountGuestAnonymous,
                      style: AppTypography.subtitle,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(loc.accountGuestHint, style: AppTypography.bodySub),
                  ],
                ),
              ),
            ],
          ),
          Divider(height: AppSpacing.xxl, color: AppTokens.stroke),
          _guestBenefitRow(AppIcons.message01, loc.accountGuestBenefitChat),
          _guestBenefitRow(
            AppIcons.cloudSavingDone01,
            loc.accountGuestBenefitSync,
          ),
          _guestBenefitRow(AppIcons.ticket01, loc.accountGuestBenefitRequests),
        ],
      ),
    );
  }

  Widget _guestBenefitRow(Object icon, String label) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppTokens.accentSoft,
              borderRadius: BorderRadius.circular(AppRadius.sm),
            ),
            child: AppIcon(
              icon,
              size: AppIconSize.inline,
              color: AppTokens.accent,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(child: Text(label, style: AppTypography.bodySub)),
        ],
      ),
    );
  }

  double get _contentInset {
    final media = MediaQuery.of(context);
    final width = media.size.width - media.padding.horizontal;
    return ((width - 720) / 2).clamp(AppSpacing.gutter(width), double.infinity);
  }

  Widget _profileView(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final uid = social.uid;
    if (uid == null) return Center(child: Text(loc.friendsSignIn));
    final repo = ProfileRepository(uid);
    return ProfileLayout(
      key: ValueKey(uid),
      repo: repo,
      profile: profile,
      document: social.accountDocument,
      fallbackName: social.nickname,
      heroTag: _avatarTag,
      showBack: !widget.embedded,
      status: 'self',
      access: const {'boardPrivacy': true, 'wishlistPrivacy': true},
      ownerRole: nchatNormalizeRole(_role.isNotEmpty ? _role : profile.role),
      createdAt: social.accountCreatedAt,
      onRank: () =>
          AndroidRoutes.push(context, const AndroidRankAchievementsPage()),
      actions: ProfileActionBar(
        status: 'self',
        onAction: (action) async {
          switch (action) {
            case ProfileCommand.edit:
              await AndroidRoutes.push(
                context,
                EditProfilePage(avatarTag: _avatarTag),
              );
              if (mounted) setState(() {});
            case ProfileCommand.settings:
              await AndroidRoutes.push(
                context,
                const AndroidNChatSettingsPage(),
              );
            case ProfileCommand.share:
              await shareNovaProfile(uid, context: context);
            default:
              throw StateError('Unexpected visitor action');
          }
        },
      ),
      accountTools: [
        const SizedBox(height: AppSpacing.lg),
        _ActivityCard(key: ValueKey(uid)),
        const SizedBox(height: AppSpacing.md),
        const AppSurface(border: false, child: AvatarDecorationTile()),
        _rewardsSection(loc),
        const SizedBox(height: AppSpacing.lg),
        ..._accountInfoGroup(loc, profile),
        ..._connectionsSection(loc),
        ..._noteSection(loc),
        const SizedBox(height: AppSpacing.lg),
        _sessionActions(loc),
      ],
    );
  }

  static const _groupHeaderPad = EdgeInsets.only(bottom: AppSpacing.sm);

  Widget _valueRow({
    required Object icon,
    required String value,
    required String label,
    VoidCallback? onTap,
    bool copyable = false,
    Widget? trailing,
  }) {
    final Widget? tail =
        trailing ??
        (copyable
            ? AppIcon(
                AppIcons.copy01,
                size: AppIconSize.inline,
                color: AppTokens.textSub,
              )
            : onTap != null
            ? AppIcon(
                AppIcons.arrowRight01,
                size: AppIconSize.inline,
                color: AppTokens.textSub,
              )
            : null);
    return FluentTile(
      icon: icon,
      title: value,
      description: label,
      trailing: tail,
      onTap: onTap,
    );
  }

  List<Widget> _accountInfoGroup(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final uid = social.uid ?? '';
    final rows = <Widget>[
      _valueRow(
        icon: AppIcons.mailAtSign01,
        value: profile.username.isEmpty
            ? loc.profileNoConnections
            : '@${profile.username}',
        label: loc.ncUsername,
        copyable: profile.username.isNotEmpty,
        onTap: profile.username.isEmpty
            ? null
            : () => copyProfileValue(context, '@${profile.username}'),
      ),
    ];
    if (uid.isNotEmpty) {
      rows.addAll([
        _valueRow(
          icon: AppIcons.userCircle,
          value: uid,
          label: loc.accountUid,
          copyable: true,
          onTap: () => copyProfileValue(context, uid),
        ),
        if (social.memberUid != null)
          FluentTile(
            icon: AppIcons.link02,
            title: loc.spLink,
            onTap: () =>
                copyProfileValue(context, novaProfileLink(uid).toString()),
          ),
      ]);
    }
    final subscriberRole = social.subscriberRole;
    if (subscriberRole.isNotEmpty) {
      rows.add(
        _valueRow(
          icon: AppIcons.crown,
          value: subscriberRole.replaceAll('_', ' ').toUpperCase(),
          label: loc.subTitle,
        ),
      );
    }
    return [
      FluentOverline(loc.ncAccountInfo, padding: _groupHeaderPad),
      FluentTileGroup(margin: EdgeInsets.zero, children: rows),
      const SizedBox(height: AppSpacing.sm),
      _syncLine(loc),
    ];
  }

  Widget _rewardsSection(AppLocalizations loc) {
    final access = SubscriptionAccess.instance.state;
    return ListenableBuilder(
      listenable: access,
      builder: (context, _) {
        final rows = <Widget>[
          if (access.value.visible)
            _valueRow(
              icon: AppIcons.favouriteCircle,
              value: loc.subTitle,
              label: loc.subEntrySub,
              onTap: () => MonetizationRoutes.open(
                context,
                MonetizationRoutes.subscription,
              ),
            ),
          if (_isAdmin)
            _valueRow(
              icon: AppIcons.shieldUser,
              value: loc.orbsAdminReview,
              label: loc.orbsAdminReviewSub,
              onTap: () => MonetizationRoutes.open(
                context,
                MonetizationRoutes.orbsAdmin,
              ),
            ),
        ];
        if (rows.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppSpacing.lg),
            FluentOverline(loc.accountRewardsSection, padding: _groupHeaderPad),
            FluentTileGroup(margin: EdgeInsets.zero, children: rows),
          ],
        );
      },
    );
  }

  List<Widget> _connectionsSection(AppLocalizations loc) {
    final conns = SocialService.instance.connections;
    return [
      const SizedBox(height: AppSpacing.lg),
      FluentOverline(loc.profileConnections, padding: _groupHeaderPad),
      FluentNavTile(
        icon: AppIcons.link02,
        title: loc.epAddLink,
        description: loc.epShowLinks,
        onTap: () =>
            AndroidRoutes.push(context, const EditProfilePage.connections()),
      ),
      if (conns.isNotEmpty)
        FluentTileGroup(
          margin: EdgeInsets.zero,
          children: conns.map(_connectionTile).toList(),
        ),
    ];
  }

  Widget _connectionTile(ProfileConnection c) {
    return _valueRow(
      icon: AppIcons.link02,
      value: c.label.isNotEmpty ? c.label : c.type,
      label: _capitalize(c.type),
      onTap: c.url.isEmpty ? null : () => openProfileUrl(context, c.url),
      trailing: c.verified
          ? AppIcon(
              AppIcons.checkmarkBadge01,
              size: AppIconSize.sm,
              color: AppTokens.accent,
            )
          : null,
    );
  }

  List<Widget> _noteSection(AppLocalizations loc) {
    final uid = SocialService.instance.uid;
    return [
      const SizedBox(height: AppSpacing.lg),
      FluentOverline(loc.profileNote, padding: _groupHeaderPad),
      AppTextField(
        controller: _noteCtrl,
        hint: loc.profileNoteHint,
        maxLines: 3,
        maxLength: 300,
        onChanged: (value) {
          if (uid != null) SocialService.instance.setNote(uid, value);
        },
      ),
    ];
  }

  Widget _syncLine(AppLocalizations loc) {
    final social = SocialService.instance;
    final online = social.isOnline;
    return Row(
      children: [
        AppIcon(
          online ? AppIcons.checkmarkCircle02 : AppIcons.smartPhone01,
          size: AppIconSize.sm,
          color: AppTokens.textSub,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            online ? loc.accountSynced : loc.accountLocal,
            style: AppTypography.caption,
          ),
        ),
      ],
    );
  }

  Widget _sessionActions(AppLocalizations loc) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    if (user == null || user.anonymous) return const SizedBox.shrink();
    return AppButton.subtleDanger(
      label: loc.ncLogOut,
      icon: AppIcons.logout01,
      expand: true,
      onPressed: auth.isBusy
          ? null
          : () async {
              if (!await confirmSignOut(context, auth)) return;
              if (mounted) await _afterAuthChange();
            },
    );
  }
}

class _ActivityCard extends StatefulWidget {
  const _ActivityCard({super.key});

  @override
  State<_ActivityCard> createState() => _ActivityCardState();
}

class _ActivityCardState extends State<_ActivityCard> {
  late Future<int?> _friends = SocialService.instance.friendCount();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final orbs = _stat(
      AppIcons.diamond01,
      loc.profileOrbs,
      NumberFormat.decimalPattern(loc.localeName)
          .format(SocialService.instance.orbsBalance),
    );
    final friends = FutureBuilder<int?>(
      future: _friends,
      builder: (context, snap) => AppAnimatedCard(
        border: false,
        onTap: () async {
          await AndroidRoutes.push(context, const AndroidFriendsPage());
          if (mounted) {
            setState(() => _friends = SocialService.instance.friendCount());
          }
        },
        child: _stat(
          AppIcons.userCircle,
          loc.profileFriends,
          snap.hasData
              ? NumberFormat.decimalPattern(loc.localeName).format(snap.data)
              : '—',
        ),
      ),
    );
    final balance = AppAnimatedCard(
      border: false,
      onTap: () =>
          MonetizationRoutes.open(context, MonetizationRoutes.orbsLedger),
      child: orbs,
    );
    if (MediaQuery.textScalerOf(context).scale(15) > 20 ||
        MediaQuery.sizeOf(context).width < 360) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          friends,
          const SizedBox(height: AppSpacing.sm),
          balance,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: friends),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: balance),
      ],
    );
  }

  Widget _stat(Object icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(icon, size: AppIconSize.md, color: AppTokens.accent),
              const SizedBox(width: AppSpacing.sm),
              Expanded(
                child: AppSwap(
                  child: Text(
                    value,
                    key: ValueKey(value),
                    style: AppTypography.subtitle,
                  ),
                ),
              ),
              AppIcon(
                AppIcons.arrowRight01,
                size: AppIconSize.inline,
                color: AppTokens.textSub,
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(label, style: AppTypography.caption),
        ],
      ),
    );
  }
}
