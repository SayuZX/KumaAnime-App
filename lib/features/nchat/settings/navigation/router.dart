import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:hive/hive.dart' show HiveError;
import 'package:kumaanime/core/app/emojiFontService.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/app_icons/app_icons.dart';
import 'package:kumaanime/features/nchat/backup/backup.dart';
import 'package:kumaanime/features/nchat/moderation/center.dart';
import 'package:kumaanime/features/nchat/moderation/policy.dart';
import 'package:kumaanime/features/nchat/moderation/repository.dart';
import 'package:kumaanime/features/nchat/notifications/notification_center.dart';
import 'package:kumaanime/features/nchat/settings/nchat_settings.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/settings/sections/language.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidArchivedChatsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatFoldersPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccessibilityPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidGeneralPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidLogsPage.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/pages/settingPages/novaSummary.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../security/device_protection.dart';
import '../security/devices_page.dart';
import '../security/security_page.dart';
import '../security/session_client.dart';
import 'about.dart';
import 'catalog.dart';
import 'history.dart';
import 'setting_anchor.dart';

HubCatalog hubCatalog(AppLocalizations l, PackageInfo? package) {
  final social = SocialService.instance;
  final settings = NChatSettings.instance;
  final user = NChatSessionClient.instance.user;
  return buildHubCatalog(
    l,
    member: social.memberUid != null,
    moderator: canModerateNova(social.profile),
    subscription: SubscriptionAccess.instance.state.value.visible,
    mobile: DeviceProtection.instance.supported,
    emailVerified: user?.emailVerified ?? true,
    googleAccount: user?.providerData.any((info) => info.providerId == 'google.com') == true,
    passwordAccount: user != null && user.email != null &&
        user.providerData.any((info) => info.providerId == 'password'),
    authenticatorEnrollment: RemoteFlags.instance.getBool(
      RemoteFlagKeys.authenticatorEnrollment,
    ),
    developer: NChatPrefsService.instance.prefs.developerMode,
    language: LanguageSettings.languages[l.localeName] ?? l.localeName,
    version: buildLabel(package),
    emoji: EmojiFontService.instance.displayName.value,
    displayName: social.nickname,
    handle: social.profile.username.isEmpty
        ? null
        : '@${social.profile.username}',
    flag: settings.flag,
    number: settings.number,
    locked: DeviceProtection.instance.protected,
    syncing: settings.syncing,
  );
}

Listenable hubChanges() => Listenable.merge([
  SocialService.instance.profileNotifier,
  NChatSettings.instance.syncActivity,
  for (final key in const [
    'presence', 'sendOnEnter', 'notifications', 'quietHours',
    'cacheLimitMB', 'dataSaver', 'unreadMarks',
  ])
    NChatSettings.instance.changes(key),
  SubscriptionAccess.instance.state,
  NChatPrefsService.instance,
  EmojiFontService.instance.displayName,
  DeviceProtection.instance,
  RemoteFlags.instance.revision,
]);

Future<void> openHubEntry(
  BuildContext context,
  HubEntry entry, {
  String query = '',
  PackageInfo? package,
}) async {
  final uid = SocialService.instance.memberUid;
  final loc = AppLocalizations.of(context);
  if (!hubCatalog(loc, package).entries.containsKey(entry.id)) return;
  final saved = SettingsHistory(uid).store(id: entry.id, query: query);
  unawaited(saved.then((ok) {
    if (!ok && context.mounted && uid == SocialService.instance.memberUid) {
      AppNotification.warning(loc.nsRecentFailed);
    }
  }));
  final Widget? page = switch (entry.page) {
    'account' => const AndroidNChatAccountPage(),
    'standing' => const AndroidNChatAccountPage(standing: true),
    'moderation' => ModeratorCenter(repository: ModerationRepository.member(uid!)),
    'profile' => AndroidUserProfilePage(
      peerUid: uid!,
      peerInfo: const {},
      heroTag: 'nchat.settings.$uid',
    ),
    'login' => const SessionPage(),
    'edit' => const EditProfilePage(),
    'privacy' => const NChatPrivacyPage(),
    'policies' => const NovaPolicyCenter(),
    'security' => const NChatSecurityPage(),
    'devices' => const NChatDevicesPage(),
    'appearance' => NChatAppearancePage(
      initialTab: entry.anchor ?? 'appearance',
    ),
    'behavior' => const NChatBehaviorPage(),
    'notifications' => const NChatNotificationSettings(),
    'center' => const NChatNotificationCenter(),
    'voice' => const NChatVoiceVideoPage(),
    'storage' => const NChatStoragePage(),
    'data' => const NChatDataPage(),
    'backup' => const ChatBackupPage(),
    'premium' => const AndroidSubscriptionPage(),
    'accessibility' => const AndroidNChatAccessibilityPage(),
    'language' => const LanguageSettings(embedded: false),
    'folders' => const AndroidChatFoldersPage(),
    'archive' => const AndroidArchivedChatsPage(),
    'clan' => const AndroidClanPage(),
    'icon' => const AppIconSettingsPage(),
    'advanced' => const AndroidGeneralPage(),
    'support' => const AndroidSupportPage(),
    'about' => NChatAboutPage(package: package),
    'logs' => const AndroidLogsPage(initialTab: 1),
    _ => null,
  };
  FocusScope.of(context).unfocus();
  if (page != null) {
    await NChatRoutes.push<void>(
      context,
      entry.anchor == null
          ? page
          : SettingsTarget(id: entry.anchor!, child: page),
    );
  } else {
    switch (entry.id) {
      case 'blocked':
        await showBlockedAccounts(context);
      case 'issues':
        await NovaLinks.open(context, '${NovaLinks.repository}/issues');
      case 'emoji':
        await _emoji(context, loc);
    }
  }
}

Future<void> _emoji(BuildContext context, AppLocalizations loc) async {
  final service = EmojiFontService.instance;
  final pick = await AppBottomSheet.show<bool>(
    context,
    title: loc.ncEmojiFont,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(loc.ncEmojiFontHelp, style: AppTypography.bodySub),
        const SizedBox(height: AppSpacing.md),
        AppSheetOption(
          icon: AppIcons.smile,
          label: loc.ncEmojiFontSystem,
          selected: !service.active,
          onTap: () => Navigator.pop(context, false),
        ),
        AppSheetOption(
          icon: AppIcons.fileImport,
          label: loc.ncEmojiFontImport,
          description: loc.ncEmojiFontFormats,
          selected: service.active,
          onTap: () => Navigator.pop(context, true),
        ),
      ],
    ),
  );
  if (!context.mounted || pick == null) return;
  try {
    if (pick) {
      final file = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: EmojiFontService.allowedExtensions.toList(),
      );
      if (file?.path == null || !context.mounted) return;
      await service.import(file!.path!, label: file.name);
    } else {
      if (!service.active) return;
      await service.clear();
    }
    AppNotification.info(loc.ncEmojiFontRestart);
  } on FormatException {
    AppNotification.error(loc.ncEmojiFontFormats);
  } on HiveError catch (error) {
    AppNotification.error(novaErrorText(loc, error, fallback: loc.nsEmojiFailed));
  } on Exception catch (error) {
    AppNotification.error(novaErrorText(loc, error, fallback: loc.nsEmojiFailed));
  }
}

class IdentityHeader extends StatelessWidget {
  const IdentityHeader({
    super.key,
    required this.onProfile,
    required this.onEdit,
    required this.onAvatar,
  });
  final VoidCallback onProfile, onEdit, onAvatar;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final social = SocialService.instance;
    final uid = social.memberUid;
    if (uid == null) return const SizedBox.shrink();
    final profile = social.profile;
    final tag = 'nchat.settings.$uid';
    return Row(
      children: [
        Semantics(
          label: l.ncProfile,
          button: true,
          child: InkResponse(
            onTap: onAvatar,
            child: Hero(
              tag: tag,
              child: FluentAvatar(
                avatar: social.avatar,
                name: social.nickname,
                userId: uid,
                frameId: profile.avatarFrameId,
                decorationId: profile.avatarDecorationId,
                onProfile: true,
                size: AppSpacing.navBarHeight,
              ),
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: InkWell(
            onTap: onProfile,
            borderRadius: BorderRadius.circular(AppRadius.sm),
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: AppSpacing.touchTarget,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NovaIdentityName(
                    uid: uid,
                    size: 20,
                    child: Text(
                      social.nickname,
                      style: context.appColors.typography.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (profile.username.isNotEmpty)
                    Text(
                      '@${profile.username}',
                      style: context.appColors.typography.bodySub,
                    ),
                ],
              ),
            ),
          ),
        ),
        AppIconButton(
          icon: AppIcons.userEdit01,
          tooltip: l.accountEditProfile,
          onPressed: onEdit,
          tonal: true,
        ),
      ],
    );
  }
}
