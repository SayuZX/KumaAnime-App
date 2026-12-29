import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/data/settings.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidMessagesPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidSupportPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/pages/settingPages/novaSummary.dart';
import 'package:kumaanime/ui/pages/settingPages/storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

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
    await Settings().writeSettings(change);
    if (mounted) setState(() {});
  }

  void _support() {
    final auth = context.read<AuthProvider?>();
    final social = SocialService.instance;
    final role = social.profile.role.trim().toLowerCase();
    final staff =
        auth?.isLoggedIn == true &&
        social.uid == auth?.user?.uid &&
        (role == 'founder' || role == 'moderator');
    NChatRoutes.push(
      context,
      staff
          ? const NChatSupportInboxPage()
          : const AndroidSupportPage(connectOnOpen: true),
    );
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
              if (widget.android)
                SettingsRow(
                  icon: AppIcons.customerSupport,
                  tone: colors.success,
                  title: l.supportChatTitle,
                  onTap: _support,
                ),
              SettingsRow(
                icon: AppIcons.mailAtSign01,
                tone: colors.sky,
                title: l.aiContactDev,
                onTap: () => NovaLinks.open(context, NovaLinks.email),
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
              icon: AppIcons.sparkles,
              tone: colors.iris,
              title: l.receiveBetaUpdates,
              detail: l.receiveBetaUpdatesDesc,
              value: s?.receivePreReleases ?? false,
              onChanged: (v) => _write(SettingsModal(receivePreReleases: v)),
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
