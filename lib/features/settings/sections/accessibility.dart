import 'package:intl/intl.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/providers/appProvider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AccessibilitySettings extends StatelessWidget {
  const AccessibilitySettings({super.key, required this.embedded});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final percent = NumberFormat.percentPattern(l.localeName);
    context.select<AppProvider, int>((app) => app.appearanceRevision);
    final save = context.read<AppProvider>().updateAppearance;
    final s = currentUserSettings;
    return SettingsDetail(
      title: l.ncAccessibility,
      embedded: embedded,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: AppSliderCard(
            title: l.apTextSize,
            value: s?.textScale ?? 1,
            min: .8,
            max: 1.4,
            formatValue: percent.format,
            resetLabel: l.ncResetDefault,
            onChanged: (v) => save(SettingsModal(textScale: v)),
            onReset: () => save(SettingsModal(textScale: 1)),
          ),
        ),
        FluentOverline(l.apAnimation),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.layers01,
              tone: colors.iris,
              title: l.apReduceMotion,
              detail: l.apReduceMotionDesc,
              value: s?.reduceMotion ?? false,
              onChanged: (v) => save(SettingsModal(reduceMotion: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.zap,
              tone: colors.success,
              title: l.apAutoReduceLowBattery,
              detail: l.apAutoReduceLowBatteryDesc,
              value: s?.autoReduceOnLowBattery ?? true,
              onChanged: (v) => save(SettingsModal(autoReduceOnLowBattery: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.touch01,
              tone: colors.sky,
              title: l.novaSettingsHaptics,
              detail: l.novaSettingsHapticsDetail,
              value: s?.hapticFeedback ?? true,
              onChanged: (v) => save(SettingsModal(hapticFeedback: v)),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: AppSliderCard(
            title: l.apAnimationIntensity,
            value: s?.animationIntensity ?? 1,
            min: 0,
            max: 1,
            formatValue: percent.format,
            resetLabel: l.ncResetDefault,
            onChanged: (v) => save(SettingsModal(animationIntensity: v)),
            onReset: () => save(SettingsModal(animationIntensity: 1)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: AppHelperText(l.apAnimationHelp),
        ),
      ],
    );
  }
}
