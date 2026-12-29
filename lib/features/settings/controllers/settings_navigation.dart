import 'package:kumaanime/core/monetization/subscriptionAccess.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/features/avatar_decoration/avatar_decoration.dart';
import 'package:kumaanime/features/music/settings/music_settings.dart';
import 'package:kumaanime/features/settings/sections/accessibility.dart';
import 'package:kumaanime/features/settings/sections/language.dart';
import 'package:kumaanime/features/settings/sections/privacy.dart';
import 'package:kumaanime/ui/android/pages/account/androidAccountPage.dart';
import 'package:kumaanime/ui/android/pages/account/androidRankingPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatSettingsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:kumaanime/features/requests/requests.dart' show AndroidRequestsPage;
import 'package:kumaanime/ui/android/pages/settings/androidAppearancePage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidAudioPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidNotificationsPage.dart';
import 'package:kumaanime/ui/android/pages/settings/androidPlaybackPage.dart';
import 'package:kumaanime/ui/android/shell/androidShell.dart';
import 'package:kumaanime/ui/pages/auth/sessionPage.dart';
import 'package:kumaanime/ui/pages/messages/messagesEntry.dart';
import 'package:kumaanime/ui/pages/settingPages/account.dart';
import 'package:kumaanime/ui/pages/settingPages/appInfo.dart';
import 'package:kumaanime/ui/pages/settingPages/appearance.dart';
import 'package:kumaanime/ui/pages/settingPages/audio.dart';
import 'package:kumaanime/ui/pages/settingPages/content.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:kumaanime/ui/pages/settingPages/general.dart';
import 'package:kumaanime/ui/pages/settingPages/notifications.dart';
import 'package:kumaanime/ui/pages/settingPages/playback.dart';
import 'package:kumaanime/ui/pages/settingPages/settingsRegistry.dart';
import 'package:kumaanime/ui/pages/settingPages/storage.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitle.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

void openSettingsTarget(
  BuildContext context,
  SettingsTarget target, {
  required bool android,
}) {
  switch (target) {
    case SettingsTarget.updates:
      openUpdateCenter(context);
    case SettingsTarget.music:
      openMusicSettings(context, context.read<MusicController>());
    case SettingsTarget.subscription:
      if (SubscriptionAccess.instance.state.value.visible) {
        MonetizationRoutes.open(context, MonetizationRoutes.subscription);
      }
    case SettingsTarget.messages:
      final shell = android ? AndroidShell.of(context) : null;
      if (shell != null) {
        shell.select(AndroidTab.messages);
      } else {
        Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const MessagesEntry()));
      }
    case SettingsTarget.chat:
      // Enter through the same role, policy and onboarding checks as the inbox.
      NChatRoutes.push(
        context,
        AndroidMessagesPage(
          onBack: () => Navigator.of(context).maybePop(),
          workspaceBuilder: (_, _) => const AndroidNChatSettingsPage(),
        ),
      );
    default:
      Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => settingsDetailPage(target, android: android),
        ),
      );
  }
}

Widget settingsDetailPage(
  SettingsTarget target, {
  required bool android,
  bool embedded = false,
}) => switch (target) {
  SettingsTarget.login => const SessionPage(),
  SettingsTarget.account =>
    android ? const AndroidAccountPage() : AccountSetting(embedded: embedded),
  SettingsTarget.edit => const EditProfilePage(),
  SettingsTarget.avatarDecoration => const NovaCosmeticPicker(),
  SettingsTarget.ranking => const AndroidRankingPage(),
  SettingsTarget.request => AndroidRequestsPage(embedded: embedded),
  SettingsTarget.appearance =>
    android
        ? const AndroidAppearancePage()
        : AppearanceSetting(embedded: embedded),
  SettingsTarget.personalization => ContentSetting(
    embedded: embedded,
    android: android,
  ),
  SettingsTarget.language => LanguageSettings(embedded: embedded),
  SettingsTarget.accessibility => AccessibilitySettings(embedded: embedded),
  SettingsTarget.video =>
    android ? const AndroidPlaybackPage() : PlaybackSetting(embedded: embedded),
  SettingsTarget.subtitles => SubtitleSettingPage(android: android),
  SettingsTarget.audio =>
    android ? const AndroidAudioPage() : AudioSetting(embedded: embedded),
  SettingsTarget.notifications =>
    android
        ? const AndroidNotificationsPage()
        : NotificationSetting(embedded: embedded),
  SettingsTarget.storage => StorageSetting(
    embedded: embedded,
    android: android,
  ),
  SettingsTarget.privacy => PrivacySettings(embedded: embedded),
  SettingsTarget.help => GeneralSetting(embedded: embedded, android: android),
  SettingsTarget.about => AppInfoSetting(embedded: embedded, android: android),
  SettingsTarget.updates ||
  SettingsTarget.music ||
  SettingsTarget.subscription ||
  SettingsTarget.messages ||
  SettingsTarget.chat => throw ArgumentError.value(
    target,
    'target',
    'Requires the feature navigator',
  ),
};
