import 'dart:io';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/notifications/newsNotificationService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/update/update.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/widgets/preference.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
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
  final _settings = NChatSettings.instance;
  bool _saving = false;

  Future<void> _write(SettingsModal change, {bool reset = false}) async {
    if (_saving) return;
    final loc = AppLocalizations.of(context);
    final news = NewsNotificationService.instance;
    final previous = currentUserSettings?.notifyNews ?? false;
    final next = reset ? false : change.notifyNews ?? previous;
    setState(() => _saving = true);
    try {
      if (next != previous) await news.setSubscription(next);
      final saved = await saveSettings(
        change,
        reset: reset ? const ['notifyNews', 'notifyDownloadComplete'] : const [],
      );
      if (!saved && next != previous) await news.syncSubscription();
      if (saved && reset && mounted) AppNotification.success(loc.ntfNotificationsReset);
    } on Exception catch (error) {
      if (mounted) AppNotification.error(novaErrorText(loc, error, fallback: loc.ntfNewsFailed));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = currentUserSettings;
    return SettingsDetail(
      title: l.settingsNotifications,
      embedded: widget.embedded,
      children: [
        ListenableBuilder(
          listenable: _settings,
          builder: (context, _) {
            if (_settings.owner == null) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FluentOverline(l.novaSettingsAccount),
                const NChatSettingsSync(),
                SettingsRows(
                  children: [
                    SettingsSwitch(
                      icon: AppIcons.notification03,
                      tone: colors.danger,
                      title: l.nvReleaseAlerts,
                      detail: l.ntfNewEpisodeAlertsDesc,
                      value: _settings.flag('contentReleaseNotifications'),
                      onChanged: (v) => applySettings(context, {'contentReleaseNotifications': v}),
                    ),
                  ],
                ),
              ],
            );
          },
        ),
        FluentOverline(l.ntfThisDevice),
        NovaSyncIndicator(syncing: _saving),
        SettingsRows(
          children: [
            if (Platform.isAndroid)
              SettingsSwitch(
                icon: AppIcons.news01,
                tone: colors.sky,
                title: l.ntfAnimeNews,
                detail: l.ntfAnimeNewsDesc,
                value: s?.notifyNews ?? false,
                onChanged: _saving ? null : (v) => _write(SettingsModal(notifyNews: v)),
              ),
            SettingsSwitch(
              icon: AppIcons.download04,
              tone: colors.success,
              title: l.ntfDownloadComplete,
              value: s?.notifyDownloadComplete ?? true,
              onChanged: _saving ? null : (v) => _write(SettingsModal(notifyDownloadComplete: v)),
            ),
            SettingsRow(
              icon: AppIcons.refresh,
              tone: colors.iris,
              title: l.updateCenter,
              detail: l.updateAutoCheck,
              onTap: () => openUpdateCenter(context),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.ntfResetNotifications, () => _write(SettingsModal(), reset: true)),
      ],
    );
  }
}
