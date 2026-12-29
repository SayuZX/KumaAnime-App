import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/preference_controls.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:material_ui/material_ui.dart';

class NotificationSetting extends StatefulWidget {
  const NotificationSetting({super.key, this.embedded = false});
  final bool embedded;

  @override
  State<NotificationSetting> createState() => _NotificationSettingState();
}

class _NotificationSettingState extends State<NotificationSetting> {
  static const _keys = [
    'notifyNewEpisode',
    'notifyNews',
    'updateCheckFrequency',
    'notifyDownloadComplete',
  ];

  Future<void> _write(SettingsModal change) async {
    await Settings().writeSettings(change);
    if (mounted) setState(() {});
    if (change.notifyNews != null)
      await NewsNotificationService.instance.syncSubscription();
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = currentUserSettings;
    final frequencies = {
      'off': l.genDnsOff,
      'daily': l.novaSettingsDaily,
      'weekly': l.novaSettingsWeekly,
    };
    final frequency = s?.updateCheckFrequency ?? 'off';
    return SettingsDetail(
      title: l.settingsNotifications,
      embedded: widget.embedded,
      children: [
        const SizedBox(height: AppSpacing.md),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.notification03,
              tone: colors.danger,
              title: l.ntfNewEpisodeAlerts,
              detail: l.ntfNewEpisodeAlertsDesc,
              value: s?.notifyNewEpisode ?? false,
              onChanged: (v) => _write(SettingsModal(notifyNewEpisode: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.news01,
              tone: colors.sky,
              title: l.ntfAnimeNews,
              detail: l.ntfAnimeNewsDesc,
              value: s?.notifyNews ?? false,
              onChanged: (v) => _write(SettingsModal(notifyNews: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.download04,
              tone: colors.success,
              title: l.ntfDownloadComplete,
              value: s?.notifyDownloadComplete ?? true,
              onChanged: (v) =>
                  _write(SettingsModal(notifyDownloadComplete: v)),
            ),
            PreferenceChoice(
              icon: AppIcons.refresh,
              tone: colors.iris,
              title: l.ntfBackgroundUpdateCheck,
              sheetTitle: l.ntfCheckFrequency,
              selected: frequency,
              choices: frequencies,
              onChanged: (v) => _write(SettingsModal(updateCheckFrequency: v)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.ntfResetNotifications, () async {
          await Settings().resetKeys(_keys);
          if (mounted) {
            setState(() {});
            AppNotification.success(l.ntfNotificationsReset);
          }
          await NewsNotificationService.instance.syncSubscription();
        }),
      ],
    );
  }
}
