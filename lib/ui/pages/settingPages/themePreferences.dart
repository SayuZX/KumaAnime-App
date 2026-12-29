import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/themeTransition.dart';

class ThemePreferences extends StatelessWidget {
  const ThemePreferences({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final app = context.read<AppProvider>();
    final systemBlack =
        app.mode == AppThemeMode.system &&
        currentUserSettings?.amoledBackground == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(loc.uiThemeMode),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          child: Builder(
            builder: (origin) => AppThemePicker(
              selected: app.mode,
              labelOf: (mode) => switch (mode) {
                AppThemeMode.system => loc.uiSystemMode,
                AppThemeMode.light => loc.uiLightMode,
                AppThemeMode.dark => loc.uiDarkMode,
                AppThemeMode.amoled => 'AMOLED',
              },
              onChanged: (mode) =>
                  ThemeTransition.run(origin, () => app.applyThemeMode(mode)),
            ),
          ),
        ),
        if (app.mode == AppThemeMode.system) ...[
          const SizedBox(height: AppSpacing.sm),
          SettingsRows(
            children: [
              SettingsSwitch(
                icon: AppIcons.smartPhone01,
                title: loc.apAmoledBlack,
                detail: loc.apAmoledBlackDesc,
                value: systemBlack,
                onChanged: (enabled) => app.applyThemeMode(
                  AppThemeMode.system,
                  blackInSystem: enabled,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class DynamicThemeTile extends StatelessWidget {
  const DynamicThemeTile({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final enabled = context.select<AppProvider, bool>(
      (app) => app.dynamicColors,
    );
    return SettingsSwitch(
      icon: AppIcons.paintBoard,
      tone: context.appColors.iris,
      title: loc.uiMaterialTheme,
      detail: loc.uiMaterialThemeDesc,
      value: enabled,
      onChanged: (value) async {
        if (value && defaultTargetPlatform == TargetPlatform.android) {
          final info = await DeviceInfoPlugin().androidInfo;
          if (!context.mounted) return;
          if (info.version.sdkInt < 31) {
            AppNotification.warning(loc.uiAndroid12Required);
            return;
          }
        }
        await context.read<AppProvider>().setDynamicColors(value);
      },
    );
  }
}

class AppearanceFonts extends StatelessWidget {
  const AppearanceFonts({super.key});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final selected = context.select<AppProvider, String>(
      (app) => app.fontFamily,
    );
    return SettingsRows(
      indent: AppSpacing.lg,
      children: [
        for (final font in AppTypography.families)
          ListTile(
            selected: font == selected,
            selectedTileColor: palette.accentSoft,
            title: Text(
              font,
              style: palette.typography.bodyStrong.copyWith(fontFamily: font),
            ),
            trailing: AppRadioIndicator(selected: font == selected),
            onTap: () {
              if (selected != font)
                context.read<AppProvider>().updateAppearance(
                  SettingsModal(fontFamily: font),
                );
            },
          ),
      ],
    );
  }
}

/// Shared ThemePreset chips exposed across both Android and Desktop Appearance pages
/// so every built-in Nova theme choice stays preserved and accessible everywhere.
class AppearanceThemePresets extends StatelessWidget {
  const AppearanceThemePresets({super.key});

  @override
  Widget build(BuildContext context) {
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final app = context.read<AppProvider>();
    final custom =
        app.dynamicColors ||
        currentUserSettings?.accentTheme != null ||
        currentUserSettings?.accentColorValue != null;
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Wrap(
        spacing: AppSpacing.sm,
        runSpacing: AppSpacing.sm,
        children: [
          for (final preset in ThemePreset.values)
            FluentChip(
              label: preset.label,
              selected: !custom && app.preset == preset,
              selectedColor: colors.isDark ? preset.dark : preset.light,
              icon: !custom && app.preset == preset ? AppIcons.tick02 : null,
              onTap: () => app.applyTheme(preset),
            ),
        ],
      ),
    );
  }
}

/// Shared custom accent swatch row exposed across both Android and Desktop settings.
class AppearanceAccentGrid extends StatelessWidget {
  const AppearanceAccentGrid({super.key});

  @override
  Widget build(BuildContext context) {
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final app = context.read<AppProvider>();
    final selected = currentUserSettings?.accentColorValue;
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
      child: Wrap(
        spacing: AppSpacing.itemLoose,
        runSpacing: AppSpacing.itemLoose,
        children: [
          for (final preset in ThemePreset.values)
            _AppearanceSwatch(
              label: preset.label,
              fill: colors.isDark ? preset.dark : preset.light,
              selected:
                  !app.dynamicColors &&
                  selected != null &&
                  (preset.light.toARGB32() == selected ||
                      preset.dark.toARGB32() == selected),
              onTap: (value) => app.applyAccentColor(value),
            ),
          if (selected != null &&
              !app.dynamicColors &&
              !ThemePreset.values.any(
                (p) =>
                    p.light.toARGB32() == selected ||
                    p.dark.toARGB32() == selected,
              ))
            _AppearanceSwatch(
              label:
                  '#${selected.toRadixString(16).padLeft(8, '0').substring(2).toUpperCase()}',
              fill: Color(selected),
              selected: true,
              onTap: app.applyAccentColor,
            ),
        ],
      ),
    );
  }
}

class _AppearanceSwatch extends StatelessWidget {
  const _AppearanceSwatch({
    required this.label,
    required this.fill,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color fill;
  final bool selected;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final display = selected ? colors.accent : fill;
    return Semantics(
      selected: selected,
      label: label,
      child: Tooltip(
        message: label,
        child: InkResponse(
          onTap: () => onTap(fill.toARGB32()),
          child: SizedBox.square(
            dimension: AppSpacing.touchTarget,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: display,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? colors.text : colors.stroke,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: SizedBox.square(
                  dimension: 30,
                  child: selected
                      ? AppIcon(
                          AppIcons.tick02,
                          size: AppIconSize.sm,
                          color: AppColors.foreground(display),
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
