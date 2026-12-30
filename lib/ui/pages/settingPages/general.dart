import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/pages/settingPages/novaSummary.dart';
import 'package:kumaanime/ui/pages/settingPages/storage.dart';
import 'package:material_ui/material_ui.dart';

class GeneralSetting extends StatefulWidget {
  const GeneralSetting({
    super.key,
    this.embedded = false,
    this.android = false,
    this.advanced = false,
  });
  final bool embedded;
  final bool android;
  final bool advanced;

  @override
  State<GeneralSetting> createState() => _GeneralSettingState();
}

class _GeneralSettingState extends State<GeneralSetting> {
  Future<void> _write(SettingsModal change) async {
    if (!await saveSettings(change)) return;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = currentUserSettings;
    return SettingsDetail(
      title: widget.advanced ? l.ncAdvanced : l.ncSupport,
      embedded: widget.embedded,
      children: [
        if (widget.advanced)
          const DownloadPreferences(android: true)
        else ...[
          const SizedBox(height: AppSpacing.md),
          SettingsRows(
            children: [
              SettingsRow(
                icon: AppIcons.customerSupport,
                tone: colors.success,
                title: l.supportChatTitle,
                onTap: () => NovaLinks.openSupport(context),
              ),
              SettingsRow(
                icon: AppIcons.bug01,
                tone: colors.peach,
                title: l.aiReportIssue,
                onTap: () =>
                    NovaLinks.open(context, '${NovaLinks.repository}/issues'),
              ),
            ],
          ),
        ],
        FluentOverline(l.genSystemDiagnostics),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.alertCircle,
              tone: colors.warning,
              title: l.showErrors,
              detail: l.genShowErrorsDesc2,
              value: s?.showErrors ?? false,
              onChanged: (v) => _write(SettingsModal(showErrors: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.workHistory,
              tone: colors.sky,
              title: l.enableLogging,
              detail: l.enableLoggingDesc,
              value: s?.enableLogging ?? false,
              onChanged: (v) => _write(SettingsModal(enableLogging: v)),
            ),
            SettingsRow(
              icon: AppIcons.file01,
              title: l.settingsLogs,
              onTap: () async {
                await NovaLinks.logs(context, android: widget.android);
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
      ],
    );
  }
}
