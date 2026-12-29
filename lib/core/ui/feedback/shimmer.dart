import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

class KumaShimmer extends StatefulWidget {
  final Widget child;
  final bool enabled;

  const KumaShimmer({super.key, required this.child, this.enabled = true});

  @override
  State<KumaShimmer> createState() => _KumaShimmerState();
}

class _KumaShimmerState extends State<KumaShimmer>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final enabled =
        widget.enabled &&
        !AppAnimations.reduce &&
        !isLowBattery &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    if (!enabled) {
      _controller?.stop();
      return widget.child;
    }
    final controller = _controller ??= AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1500),
    );
    if (!controller.isAnimating) controller.repeat();
    final highlight = context.appColors.text.withValues(alpha: .055);
    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: controller,
        child: widget.child,
        builder: (context, child) {
          return ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
              colors: [Colors.transparent, highlight, Colors.transparent],
              stops: const [0.35, 0.5, 0.65],
              transform: _SlidingGradientTransform(controller.value),
            ).createShader(bounds),
            child: child,
          );
        },
      ),
    );
  }
}

class _SlidingGradientTransform extends GradientTransform {
  final double progress;

  const _SlidingGradientTransform(this.progress);

  @override
  Matrix4? transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * (progress * 2 - 1) * 1.5, 0, 0);
}

class ShimmerBox extends StatelessWidget {
  final double? width;
  final double? height;
  final double radius;
  final double alpha;
  final EdgeInsetsGeometry? margin;

  const ShimmerBox({
    super.key,
    this.width,
    this.height,
    this.radius = 16,
    this.alpha = 0.5,
    this.margin,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      margin: margin,
      decoration: BoxDecoration(
        color: Color.lerp(
          context.appColors.layer,
          context.appColors.scheme.surfaceContainerHighest,
          alpha,
        ),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

class ShimmerCircle extends StatelessWidget {
  final double size;
  final double alpha;

  const ShimmerCircle({super.key, required this.size, this.alpha = 0.5});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Color.lerp(
          context.appColors.layer,
          context.appColors.scheme.surfaceContainerHighest,
          alpha,
        ),
        shape: BoxShape.circle,
      ),
    );
  }
}
