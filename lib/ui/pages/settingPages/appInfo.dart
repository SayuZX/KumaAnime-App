import 'package:kumaanime/core/app/kumaSecureAssetBundle.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/pages/settingPages/novaSummary.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

class AppInfoSetting extends StatefulWidget {
  const AppInfoSetting({
    super.key,
    this.embedded = false,
    this.android = false,
  });
  final bool embedded;
  final bool android;

  @override
  State<AppInfoSetting> createState() => _AppInfoSettingState();
}

class _AppInfoSettingState extends State<AppInfoSetting> {
  late final _info = PackageInfo.fromPlatform();
  int _devTaps = 0;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l = AppLocalizations.of(context);
    return FutureBuilder<PackageInfo>(
      future: _info,
      builder: (context, data) {
        final version = data.data?.version ?? '—';
        final build = data.data?.buildNumber ?? '—';
        final date = NovaSummary.buildDate(build);
        return SettingsDetail(
          title: l.novaSettingsAbout,
          embedded: widget.embedded,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: NovaSummary(
                version: version,
                date: date,
                onLogoTap: () {
                  if (++_devTaps % 5 == 0)
                    NovaLinks.logs(context, android: widget.android);
                },
              ),
            ),
            FluentOverline(l.aiSectionApp),
            SettingsRows(
              children: [
                SettingsRow(
                  icon: AppIcons.informationCircle,
                  tone: colors.sky,
                  title: l.aiVersionInfo,
                  onTap: () => AppBottomSheet.show<void>(
                    context,
                    title: l.aiVersionInfo,
                    child: SelectableText(
                      '${l.aiRowVersion}: $version\n${l.aiRowBuild}: $build\n${l.aiRowBuildTime}: $date',
                      style: colors.typography.body.copyWith(height: 1.7),
                    ),
                  ),
                ),
                SettingsRow(
                  icon: AppIcons.clock02,
                  tone: colors.iris,
                  title: l.aiChangelog,
                  onTap: () => NovaLinks.open(
                    context,
                    '${NovaLinks.repository}/releases',
                  ),
                ),
                SettingsRow(
                  icon: AppIcons.sourceCode,
                  tone: colors.success,
                  title: l.aiLicenses,
                  detail: l.aiThirdParty,
                  onTap: () => showLicensePage(
                    context: context,
                    applicationName: 'Nova',
                    applicationVersion: version,
                  ),
                ),
              ],
            ),
            FluentOverline(l.aiSectionDeveloper),
            SettingsRows(
              indent: 60,
              children: [
                SettingsRow(
                  leading: ClipOval(
                    child: Image(
                      image: KumaAssetImage('assets/img/owner.jpg'),
                      fit: BoxFit.cover,
                      width: 36,
                      height: 36,
                      errorBuilder: (_, _, _) => CircleAvatar(
                        radius: 18,
                        backgroundColor: colors.accentSoft,
                        child: Text('RN', style: colors.typography.bodyStrong),
                      ),
                    ),
                  ),
                  title: 'Raihan Nugroho',
                  detail: l.novaSettingsDeveloper,
                ),
                SettingsRow(
                  icon: AppIcons.favourite,
                  tone: colors.danger,
                  title: l.aiCredits,
                  detail: l.aiBasedOnAnimeStream,
                  onTap: () => NovaLinks.open(
                    context,
                    'https://github.com/frostnova721/animestream',
                  ),
                ),
              ],
            ),
            FluentOverline(l.aiSectionSocial),
            SettingsRows(
              children: [
                for (final (icon, label, link) in [
                  (AppIcons.sourceCode, 'GitHub', NovaLinks.repository),
                  (AppIcons.sent, 'Telegram', 'https://t.me/kumaanime'),
                  (
                    AppIcons.message01,
                    'Discord',
                    'https://discord.gg/kumaanime',
                  ),
                ])
                  SettingsRow(
                    icon: icon,
                    tone: colors.sky,
                    title: label,
                    trailing: AppIcon(
                      AppIcons.arrowUpRight01,
                      size: 18,
                      color: colors.textSub,
                    ),
                    onTap: () => NovaLinks.open(context, link),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            Center(child: Text(l.aiMadeWith, style: colors.typography.caption)),
          ],
        );
      },
    );
  }
}
