import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/icons/app_icon.dart';

class AppIconButton extends StatelessWidget {
  final Object icon;
  final VoidCallback? onPressed;
  final String tooltip;
  final bool filled;
  final bool tonal;
  final bool? isSelected;
  final Color? color;
  final Color? backgroundColor;
  final double size;
  final double iconSize;

  const AppIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.tooltip,
    this.filled = false,
    this.tonal = false,
    this.isSelected,
    this.color,
    this.backgroundColor,
    this.size = AppSpacing.touchTarget,
    this.iconSize = AppIconSize.md,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final glyph = iconSize.clamp(0.0, AppIconSize.action);
    final fg =
        color ??
        (filled
            ? palette.onAccent
            : tonal
            ? palette.accent
            : palette.text);
    final bg =
        backgroundColor ??
        (filled
            ? palette.accent
            : tonal
            ? palette.accentSoft
            : Colors.transparent);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      iconSize: glyph,
      isSelected: isSelected,
      style: IconButton.styleFrom(
        backgroundColor: bg,
        disabledBackgroundColor: bg.a == 0 ? bg : palette.layerAlt,
        foregroundColor: fg,
        minimumSize: Size.square(size),
        visualDensity: VisualDensity.standard,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const CircleBorder(),
      ),
      icon: AppIcon(icon, size: glyph, active: isSelected == true),
    );
  }
}
