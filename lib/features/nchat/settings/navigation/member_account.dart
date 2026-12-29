import 'package:flutter/services.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaProfileCard;
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/features/nchat/settings/widgets/preference.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:material_ui/material_ui.dart';

import 'about.dart';
import 'catalog.dart';
import 'components.dart';

class NChatMemberAccount extends StatefulWidget {
  const NChatMemberAccount({
    super.key,
    required this.uid,
    required this.profile,
    required this.displayName,
    required this.catalog,
    required this.presence,
    required this.onPresence,
    required this.onOpen,
    required this.watchStanding,
    this.email,
    this.phone,
    this.subscribed = false,
    this.busy = false,
    this.initialStanding = false,
    this.onRetry,
    this.onSignOut,
  });

  final String uid, displayName;
  final UserProfile profile;
  final String? email, phone;
  final HubCatalog catalog;
  final NChatPresence? presence;
  final bool subscribed, busy, initialStanding;
  final ValueChanged<HubEntry> onOpen;
  final ValueChanged<NChatPresence> onPresence;
  final Stream<NChatStanding> Function() watchStanding;
  final VoidCallback? onRetry, onSignOut;

  @override
  State<NChatMemberAccount> createState() => _NChatMemberAccountState();
}

class _NChatMemberAccountState extends State<NChatMemberAccount> {
  late bool _standing = widget.initialStanding;

  void _open(String id) => widget.onOpen(widget.catalog.entries[id]!);

  Future<void> _choosePresence(Map<NChatPresence, String> statuses) async {
    final selected = await AppBottomSheet.choose(
      context,
      title: AppLocalizations.of(context).nchatAccountStatus,
      choices: statuses,
      selected: widget.presence!,
    );
    if (mounted && selected != null && selected != widget.presence) {
      widget.onPresence(selected);
    }
  }

  Future<void> _copy(String value, String message) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      if (mounted) AppNotification.success(message);
    } on PlatformException {
      _copyFailed();
    } on MissingPluginException {
      _copyFailed();
    }
  }

  void _copyFailed() {
    if (!mounted) return;
    AppNotification.error(AppLocalizations.of(context).ncCopyIdFailed);
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return HubScaffold(
      title: l.nchatAccountTitle,
      busy: widget.busy,
      children: [
        const SizedBox(height: AppSpacing.sm),
        _AccountIdentity(
          uid: widget.uid,
          displayName: widget.displayName,
          profile: widget.profile,
          onProfile: () => _open('profile'),
          onEdit: () => _open('edit'),
        ),
        const SizedBox(height: AppSpacing.md),
        FluentSegmented<bool>(
          margin: EdgeInsets.zero,
          values: const [false, true],
          selected: _standing,
          labelOf: (standing) =>
              standing ? l.ncStanding : l.nchatAccountSection,
          iconOf: (standing) =>
              standing ? AppIcons.award01 : AppIcons.userCircle,
          onChanged: (standing) => setState(() => _standing = standing),
        ),
        if (_standing)
          _Standing(watch: widget.watchStanding)
        else
          ..._sections(l),
      ],
    );
  }

  List<Widget> _sections(AppLocalizations l) {
    final entries = widget.catalog.entries;
    final profile = widget.profile;
    final statuses = {
      NChatPresence.online: l.nchatAccountStatusOnline,
      NChatPresence.away: l.nchatAccountStatusAway,
      NChatPresence.busy: l.nchatAccountStatusBusy,
      NChatPresence.offline: l.nchatAccountStatusOffline,
    };
    final verification = entries['security']!.attention;
    final presence = widget.presence;
    final email = widget.email;
    final phone = widget.phone;

    Widget link(String key, {String? attention, bool danger = false}) {
      final entry = entries[key]!;
      return _AccountTile(
        icon: entry.icon,
        title: entry.title,
        detail: switch (key) {
          'premium' when widget.subscribed => l.subCurrent,
          'security/delete' => null,
          _ => entry.detail,
        },
        attention: attention,
        danger: danger,
        onTap: () => _open(key),
      );
    }

    Widget identifier(Object icon, String title, String value, String copied) {
      return _AccountTile(
        icon: icon,
        title: title,
        detail: value,
        hint: l.ncCopy,
        trailing: AppIcon(
          AppIcons.copy01,
          size: AppIconSize.md,
          color: context.appColors.textSub,
        ),
        onTap: () => _copy(value, copied),
      );
    }

    return [
      const NChatSettingsSync(),
      _AccountGroup(
        title: l.ncAccountInfo,
        children: [
          if (widget.onRetry != null)
            _AccountTile(
              icon: AppIcons.refresh,
              title: l.nchatAccountStatus,
              detail: l.nsSettingsSyncFailed,
              attention: l.retry,
              onTap: widget.onRetry,
            )
          else
            _AccountTile(
              icon: AppIcons.user,
              title: l.nchatAccountStatus,
              detail: statuses[presence],
              trailing: presence == null
                  ? const AppLoading(size: AppIconSize.md)
                  : null,
              onTap: presence == null ? null : () => _choosePresence(statuses),
            ),
          if (profile.username.isNotEmpty)
            identifier(
              AppIcons.fingerPrint,
              l.nchatAccountId,
              profile.username,
              l.nchatAccountCopiedId,
            ),
          identifier(
            AppIcons.userCircle02,
            l.ahUid,
            widget.uid,
            l.ncCopiedUserId,
          ),
          if (email != null)
            _AccountTile(
              icon: AppIcons.mailOpen01,
              title: l.ncEmail,
              detail: email,
              attention: verification,
              onTap: entries.containsKey('security/email')
                  ? () => _open('security/email') : null,
            ),
          if (phone != null)
            _AccountTile(
              icon: AppIcons.smartPhone01,
              title: l.ncPhone,
              detail: phone,
            ),
        ],
      ),
      _AccountGroup(
        title: l.novaSettingsPrivacy,
        children: [
          link('privacy'),
          link('security', attention: email == null ? verification : null),
          link('blocked'),
        ],
      ),
      _AccountGroup(
        title: l.ncDevicesSessions,
        children: [link('devices'), link('devices/activity')],
      ),
      _AccountGroup(
        title: '${l.friendsTitle} & ${l.profileConnections.toLowerCase()}',
        children: [
          _AccountTile(
            icon: AppIcons.userMultiple,
            title: l.friendsTab,
            onTap: () =>
                AndroidRoutes.push(context, const AndroidFriendsPage()),
          ),
          _AccountTile(
            icon: AppIcons.userGroup,
            title: l.friendsRequestsTab,
            onTap: () => AndroidRoutes.push(
              context,
              const AndroidFriendsPage(showRequests: true),
            ),
          ),
          _AccountTile(
            icon: AppIcons.userAdd01,
            title: l.friendsAdd,
            detail: l.friendsSearchHint,
            onTap: () => AndroidRoutes.push(
              context,
              const AndroidFriendsPage(showAdd: true),
            ),
          ),
        ],
      ),
      _AccountGroup(
        title: l.ncLinkedHeading,
        children: [
          _AccountTile(
            icon: AppIcons.link02,
            title: l.ncProfileLinks,
            detail: profile.showSocialLinks
                ? l.epShowLinks
                : l.ncVisibilityPrivate,
            onTap: () => AndroidRoutes.push(
              context,
              const EditProfilePage.connections(),
            ),
          ),
        ],
      ),
      if (entries.containsKey('premium'))
        _AccountGroup(title: l.ahPremium, children: [link('premium')]),
      _AccountGroup(
        title: l.novaSettingsDevice,
        children: [
          _AccountTile(
            icon: AppIcons.settings02,
            title: l.ncSettings,
            detail: l.novaSettingsPreferences,
            onTap: () =>
                AndroidRoutes.push(context, const AndroidNChatSettingsPage()),
          ),
          link('support'),
        ],
      ),
      if (widget.onSignOut != null || entries.containsKey('security/delete'))
        _AccountGroup(
        title: l.ncAccountManagement,
        children: [
          if (widget.onSignOut != null)
            _AccountTile(
              icon: AppIcons.logout01,
              title: l.ncLogOut,
              danger: true,
              onTap: widget.onSignOut,
            ),
          if (entries.containsKey('security/delete')) link('security/delete', danger: true),
        ],
      ),
    ];
  }
}

class _AccountIdentity extends StatelessWidget {
  const _AccountIdentity({
    required this.uid,
    required this.displayName,
    required this.profile,
    required this.onProfile,
    required this.onEdit,
  });

  final String uid, displayName;
  final UserProfile profile;
  final VoidCallback onProfile, onEdit;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    const avatarSize = 64.0;
    final avatar = ExcludeSemantics(
      child: Hero(
        tag: 'nchat.settings.$uid',
        child: FluentAvatar(
          avatar: profile.avatarUrl,
          name: displayName,
          userId: uid,
          onProfile: true,
          size: avatarSize,
        ),
      ),
    );
    final identity = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(displayName, style: type.title),
        if (profile.username.isNotEmpty)
          Text('@${profile.username}', style: type.bodySub),
      ],
    );
    final edit = AppIconButton(
      icon: AppIcons.userEdit01,
      tooltip: l.accountEditProfile,
      onPressed: onEdit,
      size: AppSpacing.buttonCompact,
      tonal: true,
    );
    return NovaProfileCard(
      child: NovaNameplate(
        uid: uid,
        inChat: false,
        animate: !NChatTokens.reduceMotion,
        child: LayoutBuilder(
          builder: (context, constraints) {
            const gap = AppSpacing.sm;
            const action = AppSpacing.touchTarget + gap;
            final available =
                constraints.maxWidth - avatarSize - AppSpacing.md - action;
            final stacked =
                available < MediaQuery.textScalerOf(context).scale(14) * 8;
            return Stack(
              alignment: stacked
                  ? AlignmentDirectional.topEnd
                  : AlignmentDirectional.centerEnd,
              children: [
                Semantics(
                  button: true,
                  hint: l.ncViewProfile,
                  child: InkWell(
                    onTap: onProfile,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: stacked
                        ? SizedBox(
                            width: double.infinity,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                avatar,
                                const SizedBox(height: gap),
                                identity,
                              ],
                            ),
                          )
                        : Row(
                            children: [
                              avatar,
                              const SizedBox(width: AppSpacing.md),
                              Expanded(child: identity),
                              const SizedBox(width: action),
                            ],
                          ),
                  ),
                ),
                edit,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AccountGroup extends StatelessWidget {
  const _AccountGroup({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => NovaSection(
    title: title,
    child: FluentTileGroup(margin: EdgeInsets.zero, children: children),
  );
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.icon,
    required this.title,
    this.detail,
    this.attention,
    this.hint,
    this.danger = false,
    this.onTap,
    this.trailing,
  });

  final Object icon;
  final String title;
  final String? detail, attention, hint;
  final bool danger;
  final VoidCallback? onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final type = palette.typography;
    final subtitle = detail == null ? null : Text(detail!, style: type.bodySub);
    final arrow = Directionality.of(context) == TextDirection.rtl
        ? NovaIcons.chevronLeft
        : NovaIcons.chevronRight;
    final tile = FluentTile(
      icon: icon,
      iconColor: danger ? palette.danger : null,
      title: title,
      titleBuilder: danger
          ? (_) => Text(
              title,
              style: type.bodyStrong.copyWith(color: palette.danger),
            )
          : null,
      supporting: attention == null
          ? subtitle
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                ?subtitle,
                Text(
                  attention!,
                  style: type.bodySub.copyWith(color: palette.danger),
                ),
              ],
            ),
      trailing:
          trailing ??
          (onTap == null
              ? null
              : AppIcon(arrow, color: palette.textSub, size: AppIconSize.sm)),
      onTap: onTap,
    );
    if (onTap == null) return tile;
    return MergeSemantics(
      child: Semantics(button: true, hint: hint, child: tile),
    );
  }
}

class _Standing extends StatefulWidget {
  const _Standing({required this.watch});
  final Stream<NChatStanding> Function() watch;

  @override
  State<_Standing> createState() => _StandingState();
}

class _StandingState extends State<_Standing> {
  late Stream<NChatStanding> _stream = widget.watch();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return FluentTileGroup(
      margin: const EdgeInsets.only(top: AppSpacing.lg),
      children: [
        StreamBuilder<NChatStanding>(
          key: ObjectKey(_stream),
          stream: _stream,
          builder: (context, snapshot) {
            final empty =
                snapshot.connectionState == ConnectionState.done &&
                !snapshot.hasData;
            if (snapshot.hasError || empty) {
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
                child: NovaFeedback(
                  compact: true,
                  error: true,
                  message: l.ncStandingFailed,
                  actionLabel: l.retry,
                  onAction: () => setState(() => _stream = widget.watch()),
                ),
              );
            }
            final standing = snapshot.data;
            if (standing == null) {
              return const Padding(
                padding: AppSpacing.cardInsetsRoomy,
                child: Center(child: AppLoading()),
              );
            }
            final labels = [
              l.ncStandingAllGood,
              l.ncStandingLimited,
              l.ncStandingVeryLimited,
              l.ncStandingAtRisk,
              l.ncStandingSuspended,
            ];
            return Padding(
              padding: const EdgeInsets.all(AppSpacing.lg),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      l.ncStandingHeadline(labels[standing.index]),
                      style: type.subtitle,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  NChatStandingTrack(standing: standing, labels: labels),
                  const SizedBox(height: AppSpacing.md),
                  Text(l.ncStandingBody, style: type.bodySub),
                  if (standing != NChatStanding.allGood) ...[
                    const SizedBox(height: AppSpacing.sm),
                    Text(l.chatpSec4Body, style: type.bodySub),
                  ],
                ],
              ),
            );
          },
        ),
        _AccountTile(
          icon: AppIcons.file01,
          title: l.ncTermsOfService,
          onTap: () => AppBottomSheet.show<void>(
            context,
            title: l.ncTermsOfService,
            child: Text(l.aiTermsBody, style: type.bodySub),
          ),
        ),
        _AccountTile(
          icon: AppIcons.shieldUser,
          title: l.ncCommunityGuidelines,
          onTap: () => showCommunityGuidelines(context),
        ),
      ],
    );
  }
}
