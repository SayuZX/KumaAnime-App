import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/ui/pages/settingPages/themePreferences.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AppearanceSetting extends StatelessWidget {
  const AppearanceSetting({
    super.key,
    this.embedded = false,
    this.launcherIcons,
  });

  final bool embedded;
  final Widget? launcherIcons;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return SettingsDetail(
      title: l.novaSettingsAppearance,
      embedded: embedded,
      children: [
        const ThemePreferences(),
        const SizedBox(height: AppSpacing.sm),
        const SettingsRows(children: [DynamicThemeTile()]),
        FluentOverline(l.uiThemes),
        const AppearanceThemePresets(),
        FluentOverline(l.apAccentColor),
        const AppearanceAccentGrid(),
        if (launcherIcons != null) ...[
          FluentOverline(l.appIconTitle),
          launcherIcons!,
        ],
        FluentOverline(l.apFont),
        const AppearanceFonts(),
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.apResetAppearance, () async {
          final reset = await AppDialog.confirm(
            context,
            title: l.apResetAppearance,
            body: l.novaSettingsResetAppearanceBody,
            confirmLabel: l.ncResetDefault,
          );
          if (!reset || !context.mounted) return;
          if (await context.read<AppProvider>().resetAppearance() && context.mounted) {
            AppNotification.success(l.apThemeResetDone);
          }
        }),
      ],
    );
  }
}
