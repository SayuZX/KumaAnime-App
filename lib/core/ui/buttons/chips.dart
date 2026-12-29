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
        ? palette.textSub.withValues(alpha: 0.5)
        : active
        ? (selectedColor == null
              ? palette.onAccent
              : AppColors.foreground(accent))
        : palette.text;
    final tappable = onTap != null || onLongPress != null;
    return Semantics(
      button: tappable,
      selected: tappable ? selected : null,
      enabled: tappable ? enabled : null,
      child: Material(
        color: active ? accent : palette.layer,
        clipBehavior: Clip.antiAlias,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppAnimations.fast,
        shape: StadiumBorder(
          side: BorderSide(color: active ? accent : palette.stroke),
        ),
        child: InkWell(
          onTap: enabled ? onTap : null,
          onLongPress: enabled ? onLongPress : null,
          customBorder: const StadiumBorder(),
          child: Container(
            constraints: BoxConstraints(
              minHeight: tappable ? AppSpacing.touchTarget : 36,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: AppSpacing.md,
              vertical: AppSpacing.xs,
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
                      fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ],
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
        color: color ?? palette.accent,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: palette.typography.caption.copyWith(
          color:
              textColor ??
              (color == null ? palette.onAccent : AppColors.foreground(color!)),
          fontSize: 12,
          fontWeight: FontWeight.w700,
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
