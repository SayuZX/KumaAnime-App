import 'dart:math' as math;

import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'audio_text.dart';

class SpatialAudioVisualizer extends StatefulWidget {
  const SpatialAudioVisualizer({
    super.key,
    required this.angle,
    required this.distance,
    required this.active,
    required this.onAngleChanged,
  });

  final double angle;
  final double distance;
  final bool active;
  final ValueChanged<double> onAngleChanged;

  @override
  State<SpatialAudioVisualizer> createState() => _SpatialAudioVisualizerState();
}

class _SpatialAudioVisualizerState extends State<SpatialAudioVisualizer>
    with SingleTickerProviderStateMixin {
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );
  static const _parameter = SpatialParameter.angle;
  double _drag = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(SpatialAudioVisualizer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _syncPulse();
  }

  void _syncPulse() {
    final motion = NovaMotion.duration(context, NovaMotion.content);
    if (widget.active &&
        motion != Duration.zero &&
        NovaMotion.intensity > .25) {
      if (!_pulse.isAnimating) _pulse.repeat();
    } else if (_pulse.isAnimating) {
      _pulse.reset();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AudioText.of(context);
    final colors = context.appColors;
    final step = (_parameter.max - _parameter.min) / _parameter.divisions;
    double limit(double angle) => angle.clamp(_parameter.min, _parameter.max);
    String label(double angle) => text.value(_parameter, limit(angle));
    final angle = widget.angle;
    return Semantics(
      slider: true,
      label: text.parameter(_parameter),
      value: label(angle),
      increasedValue: label(angle + step),
      decreasedValue: label(angle - step),
      onIncrease: angle < _parameter.max
          ? () => widget.onAngleChanged(limit(angle + step))
          : null,
      onDecrease: angle > _parameter.min
          ? () => widget.onAngleChanged(limit(angle - step))
          : null,
      child: ExcludeSemantics(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = math.min(376.0, constraints.maxWidth);
            final size = Size(width, width * 192 / 360);
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (_) => _drag = widget.angle,
              onHorizontalDragUpdate: (details) {
                final delta =
                    details.delta.dx *
                    (_parameter.max - _parameter.min) /
                    (width * .7);
                _drag = limit(_drag + delta);
                final next = limit(
                  _parameter.min +
                      ((_drag - _parameter.min) / step).round() * step,
                );
                if (next != widget.angle) widget.onAngleChanged(next);
              },
              child: Column(
                children: [
                  RepaintBoundary(
                    child: Stack(
                      children: [
                        RepaintBoundary(
                          child: CustomPaint(
                            size: size,
                            painter: _Headphones(colors),
                          ),
                        ),
                        CustomPaint(
                          size: size,
                          painter: _Speakers(
                            colors,
                            angle,
                            widget.distance,
                            widget.active,
                            _pulse,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    '${text.drag} · ${label(angle)}',
                    textAlign: TextAlign.center,
                    style: colors.typography.caption,
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// The soundstage is drawn on a tilted plane in 360 × 192 design coordinates.
class _Headphones extends CustomPainter {
  const _Headphones(this.colors);
  final AppColors colors;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 360);
    canvas.translate(180, 101);
    final paint = Paint();
    final line = Paint()..style = PaintingStyle.stroke;
    const center = Offset.zero;
    final accent = colors.accent;
    final ink = colors.isDark ? colors.background : colors.text;
    final pearl = colors.isDark ? colors.text : colors.layer;
    Color alloy(double t) => Color.lerp(ink, pearl, t)!;
    final glow = Rect.fromCenter(center: center, width: 344, height: 176);
    paint.shader = RadialGradient(
      colors: [accent.withValues(alpha: .16), accent.withValues(alpha: 0)],
    ).createShader(glow);
    canvas.drawOval(glow, paint);
    for (final r in [88.0, 119.0, 150.0]) {
      canvas.drawOval(
        Rect.fromCenter(center: center, width: r * 2, height: r),
        line..color = colors.hairline,
      );
    }
    for (var i = 0; i < 72; i++) {
      final a = math.pi * i / 36;
      final direction = Offset(math.cos(a), math.sin(a) / 2);
      canvas.drawLine(
        direction * 150,
        direction * (i % 6 == 0 ? 158 : 153),
        line..color = colors.strokeStrong,
      );
    }
    final floor = Rect.fromCenter(
      center: const Offset(0, 53),
      width: 124,
      height: 13,
    );
    canvas.save();
    canvas.translate(0, floor.center.dy);
    canvas.scale(1, floor.height / floor.width);
    final circle = Rect.fromCircle(center: center, radius: floor.width / 2);
    paint.shader = RadialGradient(
      colors: [ink.withValues(alpha: .4), ink.withValues(alpha: 0)],
    ).createShader(circle);
    canvas.drawOval(circle, paint);
    canvas.restore();

    final band = Path()
      ..moveTo(-49, 10)
      ..cubicTo(-62, -81, 62, -81, 49, 10);
    line.strokeCap = StrokeCap.round;
    canvas.drawPath(
      band,
      line
        ..color = alloy(.14)
        ..strokeWidth = 13,
    );
    line.shader = LinearGradient(
      colors: [alloy(.5), alloy(.91), alloy(.48), alloy(.82), alloy(.34)],
    ).createShader(band.getBounds());
    canvas.drawPath(band.shift(const Offset(0, -2)), line..strokeWidth = 9);
    canvas.drawPath(
      band.shift(const Offset(0, -6)),
      line
        ..shader = null
        ..color = alloy(.92)
        ..strokeWidth = 1,
    );
    for (final side in [-1.0, 1.0]) {
      canvas.save();
      canvas.scale(side, 1);
      canvas.translate(45, 19);
      canvas.rotate(.23);
      void panel(Rect rect, double radius, List<Color> tones) {
        paint.shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: tones,
        ).createShader(rect);
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius)),
          paint,
        );
      }

      panel(const Rect.fromLTWH(-19, -24, 26, 59), 13, [
        alloy(.48),
        alloy(.14),
        alloy(.04),
        alloy(.26),
      ]);
      panel(const Rect.fromLTWH(-10, -27, 31, 60), 15, [
        alloy(.98),
        alloy(.65),
        alloy(.35),
      ]);
      panel(const Rect.fromLTWH(-4, -25, 25, 56), 13, [
        alloy(.72),
        alloy(.94),
        alloy(.49),
      ]);
      panel(const Rect.fromLTWH(3, -15, 2, 13), 1, [alloy(.24), alloy(.35)]);
      canvas.drawCircle(
        const Offset(7, 21),
        1.7,
        paint
          ..shader = null
          ..color = accent,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Headphones old) => old.colors != colors;
}

class _Speakers extends CustomPainter {
  _Speakers(this.colors, this.angle, this.distance, this.active, this.pulse)
    : super(repaint: active ? pulse : null);

  final AppColors colors;
  final double angle;
  final double distance;
  final bool active;
  final Animation<double> pulse;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 360);
    canvas.translate(180, 101);
    final rad = angle * math.pi / 180;
    final radius = 112 + distance * 10;
    final x = math.sin(rad) * radius;
    final y = -math.cos(rad) * radius / 2;
    final paint = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    final color = colors.accent;
    for (final side in [-1, 1]) {
      final position = Offset(x * side, y);
      canvas.save();
      canvas.translate(position.dx, position.dy);
      canvas.rotate((-position).direction);
      paint.style = PaintingStyle.stroke;
      if (active) {
        for (var i = 0; i < 3; i++) {
          final t = (pulse.value + i / 3) % 1;
          final r = 14 + 25 * t;
          canvas.drawArc(
            Rect.fromCircle(center: Offset.zero, radius: r),
            -.50,
            1.0,
            false,
            paint..color = color.withValues(alpha: math.sin(t * math.pi) * .85),
          );
        }
      }
      paint.style = PaintingStyle.fill;
      canvas.drawCircle(
        Offset.zero,
        14,
        paint..color = color.withValues(alpha: .14),
      );
      canvas.drawCircle(Offset.zero, 9, paint..color = colors.layer);
      canvas.drawCircle(Offset.zero, 7, paint..color = color);
      canvas.drawCircle(
        const Offset(1, 0),
        2.5,
        paint..color = colors.onAccent,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_Speakers old) =>
      old.colors != colors ||
      old.angle != angle ||
      old.distance != distance ||
      old.active != active ||
      old.pulse != pulse;
}
