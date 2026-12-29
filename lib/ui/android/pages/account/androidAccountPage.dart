import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/auth/models/user_badge.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/monetization/adminReviewService.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/core/social/rankSystem.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/social/xpService.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart';
import 'package:kumaanime/features/nchat/profile/content.dart'
    show openProfileUrl;
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';
import 'package:kumaanime/features/settings/widgets/avatar_decoration_tile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/account/androidRankAchievementsPage.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/widgets/badges/badge_chip.dart';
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
  final _tab = ValueNotifier(0);
  final _avatarTag = Object();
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
    _tab.value = 0;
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
    _tab.dispose();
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

  String _formatDate(DateTime date, AppLocalizations loc) =>
      DateFormat.yMMMd(loc.localeName).format(date);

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
            top: false,
            bottom: false,
            child: isGuest
                ? _guestView(loc)
                : ProfileEffectOverlay(
                    uid: SocialService.instance.uid,
                    settings: profile.profileEffect,
                    active: widget.active,
                    child: _profileView(loc, profile),
                  ),
          );
        },
      ),
    );
  }

  double get _bottomInset =>
      MediaQuery.paddingOf(context).bottom +
      (widget.embedded
          ? AndroidNavBar.height + AppSpacing.xxxl
          : AppSpacing.xxl);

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

  Widget _profileView(AppLocalizations loc, UserProfile profile) {
    final inset = _contentInset;
    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(child: _profileHeader(loc, profile)),
        PinnedHeaderSliver(
          child: ColoredBox(
            color: context.appColors.background,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: inset,
                vertical: AppSpacing.sm,
              ),
              child: ValueListenableBuilder<int>(
                valueListenable: _tab,
                builder: (context, _, _) => _tabsBar(loc),
              ),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            inset,
            AppSpacing.sm,
            inset,
            _bottomInset,
          ),
          sliver: ValueListenableBuilder<int>(
            valueListenable: _tab,
            builder: (context, tab, _) {
              final social = SocialService.instance;
              final uid = social.uid;
              if (tab != 0 && uid != null) {
                final repo = ProfileRepository(uid);
                final revision = social.accountDocument['socialRevision'];
                return tab == 1
                    ? ProfileBoard(
                        key: ValueKey(uid),
                        repo: repo,
                        revision: revision,
                      )
                    : ProfileWishlist(
                        key: ValueKey(uid),
                        repo: repo,
                        revision: revision,
                      );
              }
              return SliverList.list(
                children: [
                  for (final (index, item) in _mainTab(loc, profile).indexed)
                    if (index < 3)
                      AppEntrance(index: index, child: item)
                    else
                      item,
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  double get _contentInset {
    final media = MediaQuery.of(context);
    final width = media.size.width - media.padding.horizontal;
    return ((width - 720) / 2).clamp(AppSpacing.gutter(width), double.infinity);
  }

  Widget _profileHeader(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final uid = social.uid ?? '';
    final top = MediaQuery.paddingOf(context).top;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [profileTint(context, profile), context.appColors.background],
        ),
      ),
      child: Padding(
        padding: EdgeInsets.only(top: top),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Stack(
              children: [
                NChatProfileHeader(
                  uid: uid,
                  document: social.accountDocument,
                  profile: profile,
                  fallbackName: social.nickname,
                  heroTag: _avatarTag,
                  actions: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _editButton(loc),
                      AppIconButton(
                        icon: AppIcons.settings02,
                        tooltip: loc.ncSettings,
                        onPressed: () => AndroidRoutes.push(
                          context,
                          const AndroidNChatSettingsPage(),
                        ),
                      ),
                      AppIconButton(
                        icon: AppIcons.share01,
                        tooltip: loc.spShareContact,
                        onPressed: () =>
                            shareNovaProfile(uid, context: context),
                      ),
                    ],
                  ),
                ),
                if (!widget.embedded)
                  PositionedDirectional(
                    top: AppSpacing.sm,
                    start: AppSpacing.sm,
                    child: Material(
                      color: AppTokens.scrim,
                      shape: const CircleBorder(),
                      child: BackButton(color: AppTokens.overlayIcon),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _editButton(AppLocalizations loc) {
    return AppButton.primary(
      label: loc.accountEditProfile,
      icon: AppIcons.userEdit01,
      onPressed: () async {
        await AndroidRoutes.push(
          context,
          EditProfilePage(avatarTag: _avatarTag),
        );
        if (mounted) setState(() {});
      },
    );
  }

  Widget _tabsBar(AppLocalizations loc) {
    final labels = [loc.profileMain, loc.profileBoard, loc.profileWishlist];
    return FluentSegmented<int>(
      values: const [0, 1, 2],
      selected: _tab.value,
      labelOf: (index) => labels[index],
      margin: EdgeInsets.zero,
      onChanged: (index) => _tab.value = index,
    );
  }

  List<Widget> _mainTab(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final document = social.accountDocument;
    return [
      if (profile.aboutMe.isNotEmpty) ...[
        FluentOverline(loc.msgProfileAbout, padding: _groupHeaderPad),
        ProfileBio(text: profile.aboutMe),
      ],
      ProfileSocialLinks(profile: profile),
      ProfileActivity(document: document),
      if (social.uid case final uid?) ...[
        _ProfileProgress(key: ValueKey(('xp', uid)), uid: uid),
        if (social.memberUid != null)
          ProfileFavorites(
            repo: ProfileRepository(uid),
            revision: document['socialRevision'],
          ),
      ],
      ..._badgeSection(loc, profile),
      const SizedBox(height: AppSpacing.md),
      const AppSurface(child: AvatarDecorationTile()),
      const SizedBox(height: AppSpacing.md),
      _ActivityCard(key: ValueKey(SocialService.instance.uid)),
      const SizedBox(height: AppSpacing.md),
      AppAnimatedCard(
        onTap: () =>
            AndroidRoutes.push(context, const AndroidRankAchievementsPage()),
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Row(
          children: [
            AppIcon(
              AppIcons.star,
              color: AppTokens.warning,
              size: AppIconSize.lg,
            ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(loc.accountRankEntry, style: AppTypography.bodyStrong),
                  Text(loc.accountRankEntrySub, style: AppTypography.caption),
                ],
              ),
            ),
            AppIcon(
              AppIcons.arrowRight01,
              size: AppIconSize.md,
              color: AppTokens.textSub,
            ),
          ],
        ),
      ),
      _rewardsSection(loc),
      const SizedBox(height: AppSpacing.lg),
      ..._accountInfoGroup(loc, profile),
      ..._connectionsSection(loc),
      ..._noteSection(loc),
      const SizedBox(height: AppSpacing.xl),
      _sessionActions(loc),
    ];
  }

  String _effectiveRole(UserProfile profile) {
    final role = _role.isNotEmpty ? _role : profile.role;
    return nchatNormalizeRole(role);
  }

  static const EdgeInsets _groupHeaderPad = EdgeInsets.fromLTRB(4, 0, 4, 8);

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

  Future<void> _copyValue(String text, AppLocalizations loc) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) AppNotification.success(loc.accountCopied);
  }

  List<Widget> _accountInfoGroup(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final uid = social.uid ?? '';
    final created = social.accountCreatedAt;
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
            : () => _copyValue('@${profile.username}', loc),
      ),
    ];
    if (uid.isNotEmpty) {
      rows.add(
        _valueRow(
          icon: AppIcons.userCircle,
          value: uid,
          label: loc.accountUid,
          copyable: true,
          onTap: () => _copyValue(uid, loc),
        ),
      );
    }
    if (created != null) {
      rows.add(
        _valueRow(
          icon: AppIcons.star,
          value: _formatDate(created, loc),
          label: loc.profileMemberSince,
        ),
      );
    }
    final role = _effectiveRole(profile);
    if (role.isNotEmpty) {
      final serverBadge = profile.badge.trim();
      final showBadge =
          serverBadge.isNotEmpty &&
          serverBadge.toLowerCase() != role.toLowerCase();
      rows.add(
        _valueRow(
          icon: AppIcons.checkmarkBadge01,
          value: showBadge
              ? '${_capitalize(role)} · $serverBadge'
              : _capitalize(role),
          label: loc.accountRole,
          trailing: NChatRoleBadge.hasBadge(role)
              ? NChatRoleBadge(role: role, size: 16)
              : null,
        ),
      );
    }
    final subscriberRole = SocialService.instance.subscriberRole;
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
    ];
  }

  List<Widget> _badgeSection(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final badges = social.accountCreatedAt == null
        ? <BadgeDef>[]
        : RankSystem.earnedBadges(
            ageDays: social.accountAgeDays,
            granted: social.grantedBadges,
          );
    badges.addAll(
      social.subscriptionBadgeIds.map(RankSystem.subscriptionBadge),
    );
    return [
      AppSurface(
        padding: const EdgeInsets.all(AppSpacing.lg),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _identityPills(loc, profile),
            const SizedBox(height: AppSpacing.md),
            _syncLine(loc),
          ],
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      FluentOverline(loc.accountBadge, padding: _groupHeaderPad),
      if (badges.isEmpty)
        Text(loc.profileBoardEmpty, style: AppTypography.bodySub)
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: badges.map(_badgeChip).toList(),
        ),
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
            const SizedBox(height: 18),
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
      const SizedBox(height: 18),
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
      const SizedBox(height: 18),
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

  Widget _identityPills(AppLocalizations loc, UserProfile profile) {
    final social = SocialService.instance;
    final chips = <Widget>[];
    if (social.accountCreatedAt != null) {
      chips.add(
        FluentPill(
          label:
              '${loc.accountJoined}: ${_formatDate(social.accountCreatedAt!, loc)}',
        ),
      );
    }
    final uid = social.uid ?? '';
    if (uid.isNotEmpty) {
      final shortUid = uid.substring(0, uid.length >= 8 ? 8 : uid.length);
      chips.add(
        FluentChip(
          label: '${loc.accountUid}: $shortUid',
          icon: AppIcons.copy01,
          onTap: () async {
            await Clipboard.setData(ClipboardData(text: uid));
            if (mounted) AppNotification.success(loc.accountCopied);
          },
        ),
      );
    }
    return Wrap(spacing: 8, runSpacing: 8, children: chips);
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

  Widget _badgeChip(BadgeDef badge) {
    return FluentPill(label: badge.name);
  }

  Widget _sessionActions(AppLocalizations loc) {
    final auth = context.watch<AuthProvider>();
    final user = auth.user;
    if (user == null || user.anonymous) return const SizedBox.shrink();
    final badges = UserBadge.fromList(SocialService.instance.profile.badges);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (badges.isNotEmpty) ...[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [for (final badge in badges) BadgeChip(badge: badge)],
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        AppButton.subtleDanger(
          label: loc.ncLogOut,
          icon: AppIcons.logout01,
          expand: true,
          onPressed: auth.isBusy
              ? null
              : () async {
                  if (!await confirmSignOut(context, auth)) return;
                  if (mounted) await _afterAuthChange();
                },
        ),
      ],
    );
  }
}

class _ProfileProgress extends StatefulWidget {
  const _ProfileProgress({super.key, required this.uid});
  final String uid;

  @override
  State<_ProfileProgress> createState() => _ProfileProgressState();
}

class _ProfileProgressState extends State<_ProfileProgress> {
  late final _level = ClanService.instance.watchUserLevel(widget.uid);

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return StreamBuilder<UserLevel?>(
      stream: _level,
      builder: (context, snapshot) {
        final level = snapshot.data;
        final progress = level == null
            ? null
            : XpService.instance.getLevelProgress(level.xp);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (level != null && progress != null) ...[
              const SizedBox(height: AppSpacing.md),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  children: [
                    Text(
                      loc.ncLevel(level.level),
                      style: palette.typography.bodyStrong,
                    ),
                    Text(
                      loc.ncXpProgress(
                        level.xp,
                        XpService.instance.getXpForLevel(level.level + 1),
                      ),
                      style: palette.typography.caption,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
              TweenAnimationBuilder<double>(
                tween: Tween(end: progress),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : AppAnimations.normal,
                curve: AppAnimations.curve,
                builder: (context, value, _) =>
                    FluentProgressBar(value: value, height: 6),
              ),
            ],
          ],
        );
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
        onTap: () async {
          await AndroidRoutes.push(context, const AndroidFriendsPage());
          if (mounted)
            setState(() => _friends = SocialService.instance.friendCount());
        },
        child: _stat(
          AppIcons.userCircle,
          loc.profileFriends,
          snap.data?.toString() ?? '—',
          interactive: true,
        ),
      ),
    );
    final balance = AppSurface(child: orbs);
    if (MediaQuery.textScalerOf(context).scale(15) > 20) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          balance,
          const SizedBox(height: AppSpacing.md),
          friends,
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: balance),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: friends),
      ],
    );
  }

  Widget _stat(
    Object icon,
    String label,
    String value, {
    bool interactive = false,
  }) {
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
              if (interactive)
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
