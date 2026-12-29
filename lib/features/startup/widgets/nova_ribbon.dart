import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/theme/nova_palette.dart';

import '../animations/opening_motion.dart';

/// Vector contours and gradients of tool/launcher_icons/default.svg. Drawing
/// them directly keeps the first frame synchronous and the 90x edge sharp.
final class NovaRibbon {
  static const _viewport = 240.0;
  static const _foreground = _viewport * .68; // Adaptive foreground inset: 16%.
  static const _base = _foreground / 1024;
  static const _center = Offset(512, 512);
  static const _discRadius = 80 / _base;
  static const _adaptiveUnit = _viewport / 108 / _base;
  static const _white = Color(0xffffffff);
  static const _ink = Color(0xffe2e7ff);

  final _tail = Path()
    ..moveTo(235, 341)
    ..cubicTo(241, 276, 277, 242, 333, 242)
    ..lineTo(426, 373)
    ..lineTo(397, 622)
    ..cubicTo(385, 717, 329, 778, 234, 792)
    ..cubicTo(213, 795, 199, 782, 201, 761)
    ..close();
  final _tip = Path()
    ..moveTo(782, 509)
    ..lineTo(757, 691)
    ..cubicTo(748, 749, 716, 782, 659, 782)
    ..lineTo(566, 648)
    ..lineTo(578, 597)
    ..cubicTo(590, 533, 664, 482, 749, 481)
    ..cubicTo(771, 481, 785, 490, 782, 509)
    ..close();
  final _face = Path()
    ..moveTo(235, 341)
    ..cubicTo(241, 276, 277, 242, 333, 242)
    ..cubicTo(380, 242, 419, 268, 454, 323)
    ..lineTo(694, 691)
    ..cubicTo(710, 716, 735, 724, 754, 705)
    ..cubicTo(741, 758, 709, 782, 659, 782)
    ..cubicTo(612, 782, 573, 756, 538, 701)
    ..lineTo(298, 333)
    ..cubicTo(282, 308, 255, 310, 235, 341)
    ..close();
  final _spark =
      (Path()
            ..moveTo(715, 180)
            ..cubicTo(725, 180, 731, 186, 734, 199)
            ..cubicTo(749, 267, 769, 287, 837, 302)
            ..cubicTo(850, 305, 856, 311, 856, 321)
            ..cubicTo(856, 331, 850, 337, 837, 340)
            ..cubicTo(769, 355, 749, 375, 734, 443)
            ..cubicTo(731, 456, 725, 462, 715, 462)
            ..cubicTo(705, 462, 699, 456, 696, 443)
            ..cubicTo(681, 375, 661, 355, 593, 340)
            ..cubicTo(580, 337, 574, 331, 574, 321)
            ..cubicTo(574, 311, 580, 305, 593, 302)
            ..cubicTo(661, 287, 681, 267, 696, 199)
            ..cubicTo(699, 186, 705, 180, 715, 180)
            ..close())
          .transform(
            (Matrix4.identity()
                  ..translateByDouble(85, 32, 0, 1)
                  ..scaleByDouble(.88, .88, 1, 1))
                .storage,
          );

  // Union overlapping folds once: stroking each piece would draw seams across
  // the window, and even-odd filling the individual folds would close it.
  late final _mark = Path.combine(
    PathOperation.union,
    Path.combine(PathOperation.union, _tail, _face),
    _tip,
  )..addPath(_spark, Offset.zero);
  late final _openDisc = Path()
    ..fillType = PathFillType.evenOdd
    ..addOval(Rect.fromCircle(center: _center, radius: _discRadius))
    ..addPath(_mark, Offset.zero);
  final _outside = Path();
  final _field = Paint();
  final _layer = Paint();
  final _cut = Paint()..blendMode = BlendMode.dstOut;
  final _rim = Paint()
    ..style = PaintingStyle.stroke
    ..strokeJoin = StrokeJoin.round;
  final _shine = Paint()
    ..blendMode = BlendMode.srcATop
    ..shader = ui.Gradient.linear(
      const Offset(-18, -24),
      const Offset(18, 24),
      const [Color(0x00dadada), Color(0xe6dadada), Color(0x00dadada)],
      const [0, .5, 1],
    );
  final _sparkPaint = Paint();
  final _disc = Paint()
    ..shader = ui.Gradient.linear(
      _center - const Offset(120 / _base, 120 / _base),
      _center + const Offset(-12 / _base, 120 / _base),
      const [Color(0xff7587ec), NovaPalette.lightAccent, Color(0xff4149a9)],
      const [0, .55, 1],
    );
  final _tailPaint = Paint()
    ..shader = const LinearGradient(
      begin: Alignment(-.48, -.64),
      end: Alignment(.2, 1),
      colors: [Color(0xff9daffe), Color(0xfff2f5ff)],
    ).createShader(const Rect.fromLTRB(201, 242, 426, 792));
  final _tipPaint = Paint()
    ..shader = const LinearGradient(
      begin: Alignment(-.3, 1),
      end: Alignment(.08, -.8),
      colors: [Color(0xff9cafff), Color(0xfff6fcff)],
    ).createShader(const Rect.fromLTRB(566, 481, 782, 782));
  final _facePaint = Paint()
    ..shader = const LinearGradient(
      begin: Alignment(-.3, -.6),
      end: Alignment(.56, .7),
      colors: [_white, Color(0xfff7f8ff), Color(0xffd0d8ff)],
      stops: [0, .65, 1],
    ).createShader(const Rect.fromLTRB(235, 242, 754, 782));

  void paint(
    Canvas canvas,
    Size size,
    Color field,
    double settle,
    double dive,
  ) {
    final scale = _base * OpeningMotion.markScale(settle, dive);
    final aperture = OpeningMotion.smooth(.04, .28, dive);
    final disc = 1 - OpeningMotion.smooth(.2, .6, dive);
    final fade = 1 - OpeningMotion.smooth(.8, 1, dive);
    final partial = aperture > 0 && aperture < 1;
    // Only the partially transparent cutout requires an offscreen pass. Never
    // use dstOut directly on a shared canvas: that would erase Home itself.
    if (partial) {
      canvas.saveLayer(Offset.zero & size, _layer);
    } else {
      canvas.save();
    }
    canvas.clipRect(Offset.zero & size, doAntiAlias: false);
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale);
    canvas.translate(-512, -512);
    _field.color = field.withValues(alpha: fade);
    if (disc > 0) _disc.color = _white.withValues(alpha: disc);
    if (aperture == 1) {
      _outside
        ..reset()
        ..fillType = PathFillType.evenOdd
        ..addRect(canvas.getLocalClipBounds().inflate(1))
        ..addPath(_mark, Offset.zero);
      canvas.drawPath(_outside, _field);
      if (disc > 0) canvas.drawPath(_openDisc, _disc);
    } else {
      canvas.drawPaint(_field);
      canvas.drawCircle(_center, _discRadius, _disc);
      final tint = _white.withValues(alpha: 1 - aperture);
      canvas.drawPath(_tail, _tailPaint..color = tint);
      canvas.drawPath(_tip, _tipPaint..color = tint);
      canvas.drawPath(_face, _facePaint..color = tint);
      canvas.drawPath(_spark, _sparkPaint..color = tint);
      if (dive == 0 && settle >= .05 && settle <= .98) _glint(canvas, settle);
      if (partial)
        canvas.drawPath(
          _mark,
          _cut..color = _white.withValues(alpha: aperture),
        );
    }
    if (settle > 0) {
      // Blend the rim in from the native artwork, which has no outline.
      final contrast = field.g < .5 ? _white : NovaPalette.lightAccent;
      _rim
        ..strokeWidth = 2.5 / scale
        ..color = Color.lerp(
          contrast,
          _ink,
          disc,
        )!.withValues(alpha: settle * fade);
      canvas.drawPath(_mark, _rim);
    }
    canvas.restore();
  }

  void _glint(Canvas canvas, double settle) {
    final x = 512 + (-30 + 170 * settle - 54) * _adaptiveUnit;
    canvas.save();
    canvas.clipPath(_mark);
    canvas.translate(x, 512);
    canvas.scale(_adaptiveUnit);
    canvas.drawPaint(_shine);
    canvas.restore();
  }

  void dispose() {
    _shine.shader!.dispose();
    _disc.shader!.dispose();
    _tailPaint.shader!.dispose();
    _facePaint.shader!.dispose();
    _tipPaint.shader!.dispose();
  }
}
