import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';

class AppSurface extends StatelessWidget {
  final Widget child;
  final double radius;
  final int shadowLevel;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final bool border;
  final Clip clip;

  const AppSurface({
    super.key,
    required this.child,
    this.radius = AppRadius.lg,
    this.shadowLevel = 0,
    this.padding,
    this.margin,
    this.color,
    this.border = false,
    this.clip = Clip.antiAlias,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return Container(
      margin: margin,
      padding: padding,
      clipBehavior: clip,
      decoration: BoxDecoration(
        color: palette.surface(color: color, elevated: shadowLevel > 0),
        borderRadius: BorderRadius.circular(radius),
        border: border || MediaQuery.highContrastOf(context)
            ? Border.all(color: palette.stroke)
            : null,
        boxShadow: shadowLevel > 0 ? AppTokens.shadow(shadowLevel) : null,
      ),
      child: Material(type: MaterialType.transparency, child: child),
    );
  }
}
