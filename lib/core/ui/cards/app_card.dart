import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/core/design_system/cards/nova_card.dart';

class AppCard extends StatelessWidget {
  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final double radius;
  final int shadowLevel;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color? color;
  final bool border;

  const AppCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.radius = AppRadius.lg,
    this.shadowLevel = 0,
    this.padding,
    this.margin,
    this.color,
    this.border = false,
  });

  @override
  Widget build(BuildContext context) {
    return NovaCard(
      onTap: onTap,
      onLongPress: onLongPress,
      radius: radius,
      shadowLevel: shadowLevel,
      padding: padding,
      margin: margin,
      color: color,
      border: border,
      child: child,
    );
  }
}
