import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Reserved for the floating dock and mini player. Clip before sampling the
/// backdrop so each pass is bounded to the visible control.
class NovaGlassSurface extends StatelessWidget {
  const NovaGlassSurface({
    super.key,
    required this.child,
    required this.borderRadius,
    this.padding,
    this.margin,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final sigma = MediaQuery.highContrastOf(context) || colors.isAmoled
        ? 0.0
        : AppTokens.navBlurSigma;
    final panel = DecoratedBox(
      decoration: BoxDecoration(
        color: sigma == 0
            ? colors.layer
            : colors.layer.withValues(alpha: AppTokens.navFillAlpha),
        borderRadius: borderRadius,
        border: Border.all(color: colors.hairline, width: .75),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: AppTokens.shadow(2),
      ),
      clipBehavior: Clip.antiAlias,
      child: sigma == 0
          ? panel
          : BackdropFilter(
              filter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
              child: panel,
            ),
    );
  }
}
