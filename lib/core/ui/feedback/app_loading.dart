import 'dart:math' as math;
import 'dart:ui' show SemanticsRole;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Four dots arranged as a square that spins inward and collapses to a
/// single point, then expands back out. Used as the app-wide loading spinner.
class AppLoading extends StatefulWidget {
  final Color? color;
  final double size;
  final Duration duration;

  const AppLoading({
    super.key,
    this.color,
    this.size = 32,
    this.duration = const Duration(milliseconds: 1400),
  });

  @override
  State<AppLoading> createState() => _AppLoadingState();
}

class _AppLoadingState extends State<AppLoading>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didUpdateWidget(AppLoading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration != oldWidget.duration) {
      _controller.stop();
      _controller.duration = widget.duration;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final still =
        AppAnimations.disabled(context) ||
        !TickerMode.valuesOf(context).enabled;
    if (still && _controller.isAnimating) _controller.stop();
    if (!still && !_controller.isAnimating) _controller.repeat();
    return Semantics(
      role: SemanticsRole.loadingSpinner,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(widget.size),
          painter: _DotSquarePainter(
            color: widget.color ?? context.appColors.accent,
            animation: still ? const AlwaysStoppedAnimation(.5) : _controller,
          ),
        ),
      ),
    );
  }
}

class _DotSquarePainter extends CustomPainter {
  final Color color;
  final Animation<double> animation;

  _DotSquarePainter({required this.color, required this.animation})
    : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final progress = animation.value;
    final maxRadius = math.min(size.width, size.height) / 2 * 0.82;
    final baseDot = math.min(size.width, size.height) * 0.11;

    // Eased shrink: 1 (square) -> 0 (single point) -> 1
    final t = Curves.easeInOut.transform(
      (1 - math.cos(progress * 2 * math.pi)) / 2,
    );
    final spread = maxRadius * t;
    final rotation = progress * 2 * math.pi;
    final dotRadius = baseDot * (1 + (1 - t) * 0.6);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    for (int i = 0; i < 4; i++) {
      final angle = math.pi / 4 + i * math.pi / 2 + rotation;
      final pos = Offset(
        center.dx + spread * math.cos(angle),
        center.dy + spread * math.sin(angle),
      );
      canvas.drawCircle(pos, dotRadius, paint);
    }
  }

  @override
  bool shouldRepaint(_DotSquarePainter oldDelegate) =>
      oldDelegate.animation != animation || oldDelegate.color != color;
}
