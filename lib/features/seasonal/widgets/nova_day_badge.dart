import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../models/seasonal_calendar.dart';

/// Decorative, native-resolution art. Banner and collection images share one
/// cache entry per design, even when the same design marks several occasions.
class NovaDayBadge extends StatelessWidget {
  const NovaDayBadge({
    super.key,
    required this.occasion,
    required this.size,
    this.animate = false,
  });

  final SeasonalOccasion occasion;
  final double size;
  final bool animate;

  @override
  Widget build(BuildContext context) {
    final art = Image(
      image: ExactAssetImage(occasion.asset),
      fit: BoxFit.contain,
      excludeFromSemantics: true,
    );
    final play =
        animate &&
        TickerMode.valuesOf(context).enabled &&
        !AppAnimations.disabled(context);
    return SizedBox.square(
      dimension: size,
      child: play ? _FloatingArt(child: art) : art,
    );
  }
}

class _FloatingArt extends StatefulWidget {
  const _FloatingArt({required this.child});
  final Widget child;

  @override
  State<_FloatingArt> createState() => _FloatingArtState();
}

class _FloatingArtState extends State<_FloatingArt>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  )..repeat();

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final intensity = AppAnimations.intensity;
    return AnimatedBuilder(
      animation: _phase,
      child: widget.child,
      builder: (context, child) {
        final t = _phase.value;
        Widget art = child!;
        // Only allocate the mask layer while the diagonal highlight passes.
        if (t > .45 && t < .6) {
          final x = (t - .45) / .15 * 4 - 2;
          art = ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(x - .42, -.14),
              end: Alignment(x + .42, .14),
              colors: [
                Colors.transparent,
                Colors.white.withValues(alpha: .38 * intensity),
                Colors.transparent,
              ],
            ).createShader(bounds),
            child: art,
          );
        }
        if (t > .55 && t < .68) {
          art = CustomPaint(
            foregroundPainter: _Glint((t - .55) / .13, intensity),
            child: art,
          );
        }
        return Transform.translate(
          offset: Offset(0, 2 * intensity * math.sin(t * 4 * math.pi)),
          child: art,
        );
      },
    );
  }
}

class _Glint extends CustomPainter {
  const _Glint(this.progress, this.intensity);
  final double progress;
  final double intensity;

  static final _star = Path()
    ..moveTo(0, -1)
    ..quadraticBezierTo(.08, -.08, .8, 0)
    ..quadraticBezierTo(.08, .08, 0, 1)
    ..quadraticBezierTo(-.08, .08, -.8, 0)
    ..quadraticBezierTo(-.08, -.08, 0, -1)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    final pulse = math.sin(progress * math.pi);
    final radius = size.shortestSide * .11 * pulse;
    canvas.save();
    canvas.translate(size.width * .79, size.height * .19);
    canvas.scale(radius);
    canvas.drawPath(
      _star,
      Paint()..color = Colors.white.withValues(alpha: pulse * intensity),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Glint old) =>
      old.progress != progress || old.intensity != intensity;
}
