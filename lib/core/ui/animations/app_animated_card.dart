import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/animations/app_bounce.dart';
import 'package:kumaanime/core/ui/animations/app_pressable.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Reusable animated card built on [AppPressable] + [AppBounce].
///
/// Guarantees:
/// - Opaque surface color is preserved across idle, pressed, focused,
///   selected, and disabled states.
/// - Margin sits outside the scale transform so cards never shift neighbors.
/// - Clean [Clip.antiAlias] clipping matching [radius].
/// - Only the card's chrome updates on press; the parent page never rebuilds.
class AppAnimatedCard extends StatelessWidget {
  const AppAnimatedCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.onLongPressStart,
    this.onSecondaryTapUp,
    this.radius = AppRadius.lg,
    this.shadowLevel = 0,
    this.padding,
    this.margin,
    this.color,
    this.selectedColor,
    this.pressedColor,
    this.disabledColor,
    this.border = false,
    this.borderColor,
    this.selectedBorderColor,
    this.selected = false,
    this.enabled = true,
    this.enableScale = true,
    this.pressedScale = 0.985,
    this.clip = Clip.antiAlias,
    this.semanticsLabel,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final GestureLongPressStartCallback? onLongPressStart;
  final GestureTapUpCallback? onSecondaryTapUp;

  final double radius;
  final int shadowLevel;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final Color? selectedColor;
  final Color? pressedColor;
  final Color? disabledColor;
  final bool border;
  final Color? borderColor;
  final Color? selectedBorderColor;
  final bool selected;
  final bool enabled;
  final bool enableScale;
  final double pressedScale;
  final Clip clip;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final baseColor = palette.surface(color: color, elevated: shadowLevel > 0);
    final resolvedBorder = border
        ? (borderColor ?? palette.stroke)
        : Colors.transparent;
    final resolvedSelectedBorder = selected
        ? (selectedBorderColor ?? palette.accentBorder)
        : resolvedBorder;

    final interactive =
        onTap != null ||
        onLongPress != null ||
        onLongPressStart != null ||
        onSecondaryTapUp != null;

    if (!interactive) {
      final surface = AppSurfaceStateColors.resolve(
        base: baseColor,
        colors: palette,
        enabled: enabled,
        selected: selected,
        pressed: false,
        focused: false,
        hovered: false,
        selectedColor: selectedColor,
        disabledColor: disabledColor,
      );
      Widget staticCard = Material(
        color: surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: resolvedSelectedBorder.a > 0
              ? BorderSide(color: resolvedSelectedBorder)
              : BorderSide.none,
        ),
        clipBehavior: clip,
        child: padding != null
            ? Padding(padding: padding!, child: child)
            : child,
      );
      final shadows = AppTokens.shadow(shadowLevel);
      if (shadows.isNotEmpty) {
        staticCard = DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            boxShadow: shadows,
          ),
          child: staticCard,
        );
      }
      if (margin != null) {
        staticCard = Padding(padding: margin!, child: staticCard);
      }
      return staticCard;
    }

    return AppPressable(
      onTap: onTap,
      onLongPress: onLongPress,
      onLongPressStart: onLongPressStart,
      onSecondaryTapUp: onSecondaryTapUp,
      enabled: enabled,
      selected: selected,
      enableScale: enableScale,
      pressedScale: pressedScale,
      color: baseColor,
      selectedColor: selectedColor,
      pressedColor: pressedColor,
      disabledColor: disabledColor,
      borderColor: resolvedBorder,
      selectedBorderColor: selectedBorderColor ?? palette.accentBorder,
      borderRadius: BorderRadius.circular(radius),
      shadows: AppTokens.shadow(shadowLevel),
      padding: padding,
      margin: margin,
      clipBehavior: clip,
      semanticsLabel: semanticsLabel,
      child: child,
    );
  }
}
