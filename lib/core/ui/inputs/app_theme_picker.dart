import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/animations/app_animated_card.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/icons/app_icons.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_theme_mode.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

class AppThemePicker extends StatelessWidget {
  const AppThemePicker({
    super.key,
    required this.selected,
    required this.labelOf,
    required this.onChanged,
  });

  final AppThemeMode selected;
  final String Function(AppThemeMode) labelOf;
  final ValueChanged<AppThemeMode> onChanged;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final columns = width >= 560 * scale
            ? 4
            : width >= 252 * scale
            ? 2
            : 1;
        final itemWidth = (width - (columns - 1) * AppSpacing.sm) / columns;
        return Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final mode in AppThemeMode.values)
              SizedBox(
                width: itemWidth,
                child: _ThemeChoice(
                  mode: mode,
                  label: labelOf(mode),
                  active: mode == selected,
                  onTap: () {
                    if (mode != selected) onChanged(mode);
                  },
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ThemeChoice extends StatelessWidget {
  const _ThemeChoice({
    required this.mode,
    required this.label,
    required this.active,
    required this.onTap,
  });
  final AppThemeMode mode;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final preview = switch (mode) {
      AppThemeMode.system =>
        MediaQuery.platformBrightnessOf(context) == Brightness.dark
            ? AppColors.dark
            : AppColors.light,
      AppThemeMode.light => AppColors.light,
      AppThemeMode.dark => AppColors.dark,
      AppThemeMode.amoled => AppColors.amoled,
    };
    return Semantics(
      checked: active,
      inMutuallyExclusiveGroup: true,
      child: AppAnimatedCard(
        selected: active,
        selectedColor: colors.accentSoft,
        onTap: onTap,
        radius: AppRadius.lg,
        padding: const EdgeInsets.all(AppSpacing.itemLoose),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: preview.background,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    border: Border.all(color: colors.stroke),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: AppIcon(
                      switch (mode) {
                        AppThemeMode.system => AppIcons.smartPhone01,
                        AppThemeMode.light => Icons.light_mode_outlined,
                        AppThemeMode.dark => Icons.dark_mode_outlined,
                        AppThemeMode.amoled => Icons.contrast_rounded,
                      },
                      size: AppIconSize.md,
                      color: preview.accent,
                    ),
                  ),
                ),
                const Spacer(),
                AppIcon(
                  active ? AppIcons.checkmarkCircle02 : Icons.circle_outlined,
                  color: active ? colors.accent : colors.strokeStrong,
                  size: AppIconSize.inline,
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.itemTight),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodyStrongBase.copyWith(color: colors.text),
            ),
          ],
        ),
      ),
    );
  }
}
