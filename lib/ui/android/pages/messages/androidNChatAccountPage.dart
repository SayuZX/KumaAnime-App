import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaProfileCard;
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/nchatStandingService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/navigation/about.dart';
import 'package:kumaanime/features/nchat/settings/navigation/catalog.dart';
import 'package:kumaanime/features/nchat/settings/navigation/components.dart';
import 'package:kumaanime/features/nchat/settings/navigation/router.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatChrome.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AndroidNChatAccountPage extends StatefulWidget {
  const AndroidNChatAccountPage({super.key, this.standing = false});
  final bool standing;
  @override
  State<AndroidNChatAccountPage> createState() =>
      _AndroidNChatAccountPageState();
}

class _AndroidNChatAccountPageState extends State<AndroidNChatAccountPage> {
  final _service = NChatAccountService.instance;
  final _changes = hubChanges();
  final _social = SocialService.instance;
  bool _saving = false;
  bool _loadFailed = false;
  String? _owner;
  late bool _standing = widget.standing;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_bind);
    _bind();
  }

  void _bind() {
    final owner = _social.memberUid;
    if (owner == _owner) return;
    _owner = owner;
    _loadFailed = false;
    if (owner != null && !_service.isLoadedFor(owner)) _load();
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_bind);
    super.dispose();
  }

  Future<void> _load() async {
    final owner = _owner;
    if (_loadFailed) setState(() => _loadFailed = false);
    var failed = false;
    try {
      await _service.load();
    } on HiveError {
      failed = true;
    } on Exception {
      failed = true;
    }
    if (mounted && owner == _owner) setState(() => _loadFailed = failed);
  }

  Future<void> _status(AppLocalizations l, String uid) async {
    if (!_service.isLoaded || _saving) return;
    final selected = await AppBottomSheet.choose(
      context,
      title: l.nchatAccountStatus,
      choices: _statuses(l),
      selected: _service.prefs.presence,
    );
    if (selected == null ||
        !mounted ||
        _social.memberUid != uid ||
        selected == _service.prefs.presence)
      return;
    setState(() => _saving = true);
    final ok = await _service.setPresence(selected);
    if (!mounted) return;
    setState(() => _saving = false);
    if (!ok) AppNotification.error(l.nchatAccountSaveFailed);
  }

  Map<NChatPresence, String> _statuses(AppLocalizations l) => {
    NChatPresence.online: l.nchatAccountStatusOnline,
    NChatPresence.away: l.nchatAccountStatusAway,
    NChatPresence.busy: l.nchatAccountStatusBusy,
    NChatPresence.offline: l.nchatAccountStatusOffline,
  };

  Future<void> _copy(String value, String message) async {
    try {
      await Clipboard.setData(ClipboardData(text: value));
      AppNotification.success(message);
    } on PlatformException {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).stateErrorGeneric);
    }
  }

  Future<void> _signOut(AuthProvider auth) async {
    if (_saving) return;
    setState(() => _saving = true);
    final ok = await confirmSignOut(context, auth);
    if (!mounted) return;
    setState(() => _saving = false);
    if (ok) Navigator.of(context).popUntil((route) => route.isFirst);
  }

  Future<void> _open(HubEntry entry) async {
    await openHubEntry(context, entry);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final auth = context.watch<AuthProvider?>();
    return ListenableBuilder(
      listenable: _changes,
      builder: (context, _) {
        final entries = hubCatalog(l, null).entries;
        final uid = _social.memberUid;
        final user = NChatSessionClient.instance.user;
        if (uid == null || user == null || user.uid != uid) {
          return HubScaffold(
            title: l.nchatAccountTitle,
            children: [
              HubRow(
                icon: AppIcons.login03,
                title: l.loginSubmit,
                detail: l.accountGuestHint,
                onTap: () => AndroidRoutes.push(context, const SessionPage()),
              ),
            ],
          );
        }
        final id = _social.profile.username;
        Widget link(String key) {
          final entry = entries[key]!;
          return HubRow(
            icon: entry.icon,
            title: entry.title,
            detail: key == 'premium' && _social.hasActiveSubscription
                ? l.subCurrent
                : entry.detail,
            attention: entry.attention,
            danger: key == 'security/delete',
            onTap: () => _open(entry),
          );
        }

        return HubScaffold(
          title: l.nchatAccountTitle,
          busy: _saving,
          children: [
            const SizedBox(height: AppSpacing.sm),
            NovaProfileCard(
              child: IdentityHeader(
                onProfile: () => _open(entries['profile']!),
                onAvatar: () => _open(entries['profile']!),
                onEdit: () => _open(entries['edit']!),
              ),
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
              _Standing(key: ValueKey(uid))
            else ...[
              HubSection(
                title: l.ncAccountInfo,
                children: [
                  if (_loadFailed)
                    HubRow(
                      icon: AppIcons.refresh,
                      title: l.nchatAccountStatus,
                      detail: l.retry,
                      attention: l.stateErrorGeneric,
                      onTap: _load,
                    )
                  else
                    HubRow(
                      icon: AppIcons.user,
                      title: l.nchatAccountStatus,
                      detail: _service.isLoaded
                          ? _statuses(l)[_service.prefs.presence]
                          : null,
                      trailing: _service.isLoaded
                          ? null
                          : const AppLoading(size: AppIconSize.md),
                      onTap: _service.isLoaded ? () => _status(l, uid) : null,
                    ),
                  if (id.isNotEmpty)
                    HubRow(
                      icon: AppIcons.fingerPrint,
                      title: l.nchatAccountId,
                      detail: id,
                      trailing: AppIcon(AppIcons.copy01),
                      onTap: () => _copy(id, l.nchatAccountCopiedId),
                    ),
                  if (uid != id)
                    HubRow(
                      icon: AppIcons.userCircle02,
                      title: l.ahUid,
                      detail: uid,
                      trailing: AppIcon(AppIcons.copy01),
                      onTap: () => _copy(uid, l.ncCopiedUserId),
                    ),
                  if (user.email != null)
                    HubRow(
                      icon: AppIcons.mailOpen01,
                      title: l.ncEmail,
                      detail: user.email,
                      attention: user.emailVerified ? null : l.ahVerifyEmail,
                      onTap: () => _open(entries['security/email']!),
                    ),
                  if (user.phoneNumber != null)
                    HubRow(
                      icon: AppIcons.smartPhone01,
                      title: l.ncPhone,
                      detail: user.phoneNumber,
                    ),
                  link('security'),
                  link('devices'),
                ],
              ),
              HubSection(
                title: l.friendsTitle,
                children: [
                  HubRow(
                    icon: AppIcons.userMultiple,
                    title: l.friendsTab,
                    onTap: () =>
                        AndroidRoutes.push(context, const AndroidFriendsPage()),
                  ),
                  HubRow(
                    icon: AppIcons.userGroup,
                    title: l.friendsRequestsTab,
                    onTap: () => AndroidRoutes.push(
                      context,
                      const AndroidFriendsPage(showRequests: true),
                    ),
                  ),
                  HubRow(
                    icon: AppIcons.userAdd01,
                    title: l.friendsAdd,
                    detail: l.friendsSearchHint,
                    onTap: () => AndroidRoutes.push(
                      context,
                      const AndroidFriendsPage(showAdd: true),
                    ),
                  ),
                  link('blocked'),
                ],
              ),
              HubSection(
                title: l.profileConnections,
                children: [
                  HubRow(
                    icon: AppIcons.link02,
                    title: l.nsConnectionsPrivacy,
                    detail: _social.profile.showSocialLinks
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
                HubSection(title: l.ahPremium, children: [link('premium')]),
              HubSection(
                title: l.settingsTitle,
                children: [
                  link('privacy'),
                  HubRow(
                    icon: AppIcons.settings02,
                    title: l.ncSettings,
                    detail: l.novaSettingsPreferences,
                    onTap: () => AndroidRoutes.push(
                      context,
                      const AndroidNChatSettingsPage(),
                    ),
                  ),
                  link('support'),
                ],
              ),
              HubSection(
                title: l.ncAccountManagement,
                children: [
                  if (auth != null && auth.isLoggedIn)
                    HubRow(
                      icon: AppIcons.logout01,
                      title: l.ncLogOut,
                      danger: true,
                      onTap: () => _signOut(auth),
                    ),
                  link('security/delete'),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Standing extends StatefulWidget {
  const _Standing({super.key});
  @override
  State<_Standing> createState() => _StandingState();
}

class _StandingState extends State<_Standing> {
  final _service = NChatStandingService.instance;
  late Stream<NChatStanding> _stream = _service.watch();
  Future<void> _retry() async => setState(() => _stream = _service.watch());

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final labels = <NChatStanding, String>{
      NChatStanding.allGood: l.ncStandingAllGood,
      NChatStanding.limited: l.ncStandingLimited,
      NChatStanding.veryLimited: l.ncStandingVeryLimited,
      NChatStanding.atRisk: l.ncStandingAtRisk,
      NChatStanding.suspended: l.ncStandingSuspended,
    };
    if (!_service.available) return AndroidStateView.offline(onAction: _retry);
    return StreamBuilder<NChatStanding>(
      stream: _stream,
      builder: (context, snapshot) {
        if (snapshot.hasError) return AndroidStateView.error(onAction: _retry);
        final standing = snapshot.data;
        if (standing == null)
          return const Padding(
            padding: AppSpacing.cardInsetsRoomy,
            child: Center(child: AppLoading()),
          );
        return HubSection(
          title: l.ncStandingHeadline(labels[standing]!),
          children: [
            Padding(
              padding: AppSpacing.cardInsetsRoomy,
              child: Column(
                children: [
                  NChatStandingTrack(
                    standing: standing,
                    labels: labels.values.toList(),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  Text(l.ncStandingBody, style: AppTypography.bodySub),
                  if (standing != NChatStanding.allGood)
                    Text(l.chatpSec4Body, style: AppTypography.bodySub),
                ],
              ),
            ),
            HubRow(
              icon: AppIcons.file01,
              title: l.ncTermsOfService,
              onTap: () => AppBottomSheet.show<void>(
                context,
                title: l.ncTermsOfService,
                child: Text(l.aiTermsBody, style: AppTypography.bodySub),
              ),
            ),
            HubRow(
              icon: AppIcons.shieldUser,
              title: l.ncCommunityGuidelines,
              onTap: () => showCommunityGuidelines(context),
            ),
          ],
        );
      },
    );
  }
}
