import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';
import 'package:kumaanime/core/ui/animations/app_pressable.dart';
import 'package:kumaanime/core/ui/feedback/app_loading.dart';

enum AppButtonVariant { primary, secondary, subtle, subtleDanger, text, danger }

class AppButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final Object? icon;
  final AppButtonVariant variant;
  final bool loading;
  final bool expand;
  final double height;

  const AppButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.variant = AppButtonVariant.primary,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  });

  const AppButton.primary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  }) : variant = AppButtonVariant.primary;

  const AppButton.secondary({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  }) : variant = AppButtonVariant.secondary;

  const AppButton.subtle({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  }) : variant = AppButtonVariant.subtle;

  const AppButton.subtleDanger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  }) : variant = AppButtonVariant.subtleDanger;

  const AppButton.text({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  }) : variant = AppButtonVariant.text;

  const AppButton.danger({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.loading = false,
    this.expand = false,
    this.height = AppSpacing.buttonHeight,
  }) : variant = AppButtonVariant.danger;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final interactive = onPressed != null && !loading;
    final (background, foreground) = switch (variant) {
      AppButtonVariant.primary => (colors.accent, colors.onAccent),
      AppButtonVariant.secondary => (colors.layerAlt, colors.text),
      AppButtonVariant.subtle => (Colors.transparent, colors.accent),
      AppButtonVariant.subtleDanger => (Colors.transparent, colors.danger),
      AppButtonVariant.text => (Colors.transparent, colors.text),
      AppButtonVariant.danger => (colors.danger, colors.scheme.onError),
    };
    final ink = interactive || loading
        ? foreground
        : foreground.withValues(alpha: .54);
    return Semantics(
      button: true,
      enabled: interactive,
      liveRegion: loading,
      child: AppPressable(
        enabled: interactive || loading,
        excludeFromSemantics: true,
        onTap: interactive ? onPressed : null,
        pressedScale: .978,
        transparentSurface: background.a == 0,
        color: background,
        borderColor: variant == AppButtonVariant.secondary
            ? colors.strokeStrong
            : null,
        focusedBorderColor: colors.accent,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        highlightColor: ink.withValues(alpha: .08),
        splashColor: ink.withValues(alpha: .12),
        constraints: BoxConstraints(
          minWidth: AppSpacing.touchTarget,
          minHeight: height < AppSpacing.touchTarget
              ? AppSpacing.touchTarget
              : height,
        ),
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              AppLoading(size: AppIconSize.inline, color: ink)
            else if (icon != null)
              AppIcon(icon!, size: AppIconSize.inline, color: ink),
            if (loading || icon != null) const SizedBox(width: AppSpacing.sm),
            Flexible(
              child: Text(
                label,
                maxLines: expand ? 2 : 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodyStrongBase.copyWith(color: ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
