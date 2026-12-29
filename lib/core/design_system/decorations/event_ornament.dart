import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import 'event_decoration.dart';

/// Place only in a reserved corner. This layer contributes no hit region or label.
class NovaEventOrnament extends StatelessWidget {
  const NovaEventOrnament({super.key, this.event, this.banner = false});

  final NovaEventDecoration? event;
  final bool banner;

  @override
  Widget build(BuildContext context) {
    final selected = event ?? context.eventDecoration;
    if (selected == null) return const SizedBox.shrink();
    final image = fluentImageProvider(selected.artwork?.toString());
    final color = selected.color ?? context.appColors.accent;
    final local = CustomPaint(
      painter: _OrnamentPainter(selected.id, color, banner),
    );
    Widget art = image == null
        ? local
        : Image(
            image: ResizeImage.resizeIfNeeded(128, null, image),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => local,
          );
    if (banner &&
        context.animateEvent &&
        !AppAnimations.disabled(context) &&
        !MediaQuery.accessibleNavigationOf(context)) {
      art = TweenAnimationBuilder<double>(
        key: ValueKey(selected.id),
        duration: const Duration(milliseconds: 2600),
        tween: Tween(begin: 0, end: 1),
        builder: (_, t, child) => Opacity(
          opacity: 1 - .28 * math.pow(math.sin(t * 2 * math.pi), 2).toDouble(),
          child: child,
        ),
        child: art,
      );
    }
    return IgnorePointer(
      child: ExcludeSemantics(
        child: SizedBox(
          width: banner ? 76 : 20,
          height: banner ? 34 : 20,
          child: art,
        ),
      ),
    );
  }
}

class _OrnamentPainter extends CustomPainter {
  const _OrnamentPainter(this.id, this.color, this.banner);
  final String id;
  final Color color;
  final bool banner;

  // Only the three bundled designs enter this cache; remote IDs are unbounded.
  static final _pictures = <(String, bool), ui.Picture>{};
  static const _gold = Color(0xffffd579);
  static const _pine = Color(0xff4ec99d);
  static const _berry = Color(0xffdf3e53);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    if (!NovaEventDecoration.festive.containsKey(id)) {
      _burst(canvas, size.center(Offset.zero), size.shortestSide * .45, color);
      return;
    }
    final picture = _pictures.putIfAbsent((id, banner), () {
      final recorder = ui.PictureRecorder();
      final drawing = Canvas(recorder);
      if (id != 'new_year') _ribbon(drawing);
      if (id == 'combined' && !banner) {
        _burst(drawing, const Offset(24, 8), 7, _gold);
      } else if (id != 'christmas') {
        _burst(drawing, Offset(id == 'combined' ? 42 : 16, 14), 12, _gold);
        if (banner) {
          _burst(drawing, const Offset(67, 9), 7, Colors.white);
          final year = TextPainter(
            text: const TextSpan(
              text: '2027',
              style: TextStyle(
                fontFamily: 'NotoSans',
                fontWeight: FontWeight.w800,
                fontSize: 13,
                color: _gold,
                shadows: [Shadow(color: Colors.black87, blurRadius: 3)],
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout();
          year.paint(drawing, const Offset(34, 17));
          year.dispose();
        }
      }
      return recorder.endRecording();
    });
    canvas.save();
    canvas.scale(size.width / (banner ? 76 : 32), size.height / 34);
    canvas.drawPicture(picture);
    canvas.restore();
  }

  void _ribbon(Canvas canvas) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    paint.color = _pine;
    for (var i = 0; i < (banner && id == 'christmas' ? 15 : 6); i++) {
      final x = 4.0 + 4.6 * i;
      final y = 7 + math.sin(i / 4) * 3;
      canvas.drawLine(Offset(x - 3, y + 4), Offset(x + 4, y - 3), paint);
      canvas.drawLine(Offset(x - 3, y - 4), Offset(x + 4, y + 3), paint);
    }
    paint.color = _berry;
    final bow = Path()
      ..moveTo(16, 15)
      ..cubicTo(-4, -4, -4, 34, 16, 15)
      ..cubicTo(36, -4, 36, 34, 16, 15)
      ..moveTo(16, 14)
      ..lineTo(4, 30)
      ..lineTo(12, 28)
      ..lineTo(16, 16)
      ..lineTo(20, 28)
      ..lineTo(28, 30)
      ..close();
    canvas.drawPath(bow, paint);
    canvas.drawCircle(const Offset(16, 15), 4, paint..color = _gold);
    if (banner && id == 'christmas') {
      for (var i = 0; i < 4; i++) {
        canvas.drawCircle(
          Offset(34 + i * 11, i.isEven ? 13 : 17),
          2.5,
          paint..color = i.isEven ? _gold : Colors.white,
        );
      }
    }
  }

  void _burst(Canvas canvas, Offset center, double radius, Color ink) {
    final paint = Paint()
      ..color = ink
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 10; i++) {
      final ray = Offset.fromDirection(i * math.pi / 5, radius);
      canvas.drawLine(
        center + ray * .38,
        center + ray * (i.isEven ? 1 : .76),
        paint,
      );
    }
    canvas.drawCircle(center, 1.5, paint);
  }

  @override
  bool shouldRepaint(_OrnamentPainter old) =>
      old.id != id || old.color != color || old.banner != banner;
}
