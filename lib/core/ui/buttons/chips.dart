import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';

class FluentChip extends StatelessWidget {
  final String label;
  final bool selected;
  final bool enabled;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Object? icon;
  final Color? selectedColor;

  const FluentChip({
    super.key,
    required this.label,
    this.selected = false,
    this.enabled = true,
    this.onTap,
    this.onLongPress,
    this.icon,
    this.selectedColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final accent = selectedColor ?? palette.accent;
    final active = enabled && selected;
    final fg = !enabled
        ? palette.disabled
        : !active
        ? palette.textSub
        : selectedColor == null
        ? palette.accent
        : AppColors.foreground(accent);
    final tappable = onTap != null || onLongPress != null;
    return Semantics(
      button: tappable,
      selected: tappable ? selected : null,
      enabled: tappable ? enabled : null,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: tappable ? AppSpacing.touchTarget : 32,
              minWidth: tappable ? AppSpacing.touchTarget : 0,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Ink(
                decoration: ShapeDecoration(
                  color: active
                      ? (selectedColor == null ? palette.selected : accent)
                      : palette.layer,
                  shape: StadiumBorder(
                    side: active ? BorderSide(color: accent) : BorderSide.none,
                  ),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.md,
                  vertical: AppSpacing.sm,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      AppIcon(icon!, size: AppIconSize.sm, color: fg),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: palette.typography.caption.copyWith(
                          color: fg,
                          fontWeight: active
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class FluentBadge extends StatelessWidget {
  final String label;
  final Color? color;
  final Color? textColor;

  const FluentBadge({
    super.key,
    required this.label,
    this.color,
    this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color ?? palette.selected,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: palette.typography.caption.copyWith(
          color:
              textColor ??
              (color == null ? palette.accent : AppColors.foreground(color!)),
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

class FluentPill extends StatelessWidget {
  final String label;
  final Object? icon;
  final Color? color;

  const FluentPill({super.key, required this.label, this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final c = color ?? palette.textSub;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            AppIcon(icon!, size: AppIconSize.xs, color: c),
            const SizedBox(width: 5),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: palette.typography.caption.copyWith(
                color: c,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
