import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

class NChatTokens {
  static double get contrast => NChatPrefsService.instance.prefs.contrast;

  static Color get accent => AppTokens.accent;

  static Color get onAccent => AppTokens.onAccent;

  static Color get accentSoft => AppTokens.accentSoft;

  static Color get accentBorder => AppTokens.accentBorder;

  static Color _contrastSurface(Color base) {
    final delta = contrast - 1.0;
    if (delta == 0) return base;
    final target = delta > 0 ? AppTokens.text : AppTokens.background;
    return Color.alphaBlend(target.withValues(alpha: delta.abs() * 0.16), base);
  }

  static Color _contrastText(Color text, Color surface) {
    final softening = (1.0 - contrast).clamp(0.0, 0.5);
    if (softening == 0) return text;
    return Color.alphaBlend(surface.withValues(alpha: softening * 0.28), text);
  }

  static Color get bubbleOut => _contrastSurface(
    Color.alphaBlend(
      accent.withValues(alpha: AppTokens.isDark ? 0.23 : 0.20),
      AppTokens.layer,
    ),
  );

  static Color get onBubbleOut => _contrastText(AppTokens.text, bubbleOut);

  static Color get bubbleIn =>
      _contrastSurface(AppTokens.isDark ? AppTokens.sheet : AppTokens.layer);

  static Color get onBubbleIn => _contrastText(AppTokens.text, bubbleIn);

  static Color get wallpaperBase => AppTokens.background;

  static Color get wallpaperInk =>
      accent.withValues(alpha: AppTokens.isDark ? 0.065 : 0.05);

  static Color get floatSolid => AppTokens.sheet;

  static Color get floatFill => floatSolid;

  /// Fully opaque selected surface for chips and search highlights.
  static Color get chipSelectedSurface => Color.alphaBlend(
    accent.withValues(alpha: AppTokens.isDark ? 0.22 : 0.14),
    AppTokens.layer,
  );

  /// Fully opaque reply-quote surface blended over bubble background.
  static Color get replySurface => Color.alphaBlend(
    accent.withValues(alpha: AppTokens.isDark ? 0.065 : 0.045),
    AppTokens.isDark ? AppTokens.background : AppTokens.layerAlt,
  );

  static bool get reduceMotion =>
      AppAnimations.reduce ||
      NChatPrefsService.instance.prefs.reduceChatMotion ||
      ui.PlatformDispatcher.instance.accessibilityFeatures.disableAnimations ||
      NChatSettings.instance.flag('disableAnimations') ||
      NChatSettings.instance.number('motionPercent') <= 0;

  static Duration _motion(Duration base) {
    if (reduceMotion) return Duration.zero;
    final percent = NChatSettings.instance.number('motionPercent');
    return percent <= 0
        ? Duration.zero
        : percent == 100
        ? base
        : base * (100 / percent);
  }

  static Duration get fast => _motion(AppAnimations.fast);
  static Duration get normal => _motion(AppAnimations.normal);
  static Duration get slow => _motion(AppAnimations.slow);

  static Color get verified => const Color(0xFF3B9EFF);

  static Color presence(NChatPresence p) {
    switch (p) {
      case NChatPresence.online:
        return AppTokens.success;
      case NChatPresence.away:
        return AppTokens.warning;
      case NChatPresence.busy:
        return AppTokens.danger;
      case NChatPresence.offline:
        return AppTokens.textSub;
    }
  }

  static const int messageFontSize = 16;
  static const double avatarSize = 32;
  static const double bubblePadding = AppSpacing.md;
  static const double bubbleSpacing = AppSpacing.itemLoose;
  static const double shadowBlur = AppSpacing.sm;
  static const double previewHeight = 224;
  static const double wallpaperThumbnail = 88;
  static const double parallaxTravel = AppSpacing.lg;
  static const int wallpaperPixels = 1600;
  static const int wallpaperCompactPixels = 768;
  static const int wallpaperThumbnailPixels = 208;
  static const int wallpaperQuality = 86;
  static const double bubbleRadius = AppRadius.md;
  static const double joinedRadius = AppSpacing.itemTight;
  static const double maxBubbleWidth = 552;
  static const double maxComposerWidth = 800;
  static const int composerLines = 5;
  static const double composerElevation = 1;
  static const double bubbleTailRadius = AppSpacing.xs;
  static const double pillRadius = 26;
  static const double floatRadius = AppRadius.lg;
  static const double mediaRadius = bubbleRadius;
  static Color get mediaScrim => AppTokens.scrim.withValues(alpha: .75);
  static const double metaChipRadius = AppRadius.sm;
  static const double unreadRule = 0.5;
  static const double swipeReplyTrigger = 64;
  static const double swipeReplyMax = 88;
}

class NChatWallpaper {
  static const List<String> ids = [
    'none',
    'dots',
    'waves',
    'sakura',
    'grid',
    'glow',
  ];

  static Widget build(String id, {required Widget child}) =>
      _NChatWallpaperSurface(id: id, child: child);

  static Widget pattern(String id, Color ink) => CustomPaint(
    painter: _motifFor(id, ink),
    isComplex: true,
    child: const SizedBox.expand(),
  );
}

class _NChatWallpaperSurface extends StatelessWidget {
  const _NChatWallpaperSurface({required this.id, required this.child});

  final String id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final painter = _motifFor(id, NChatTokens.wallpaperInk);
    if (painter == null) {
      return ColoredBox(color: NChatTokens.wallpaperBase, child: child);
    }
    return ColoredBox(
      color: NChatTokens.wallpaperBase,
      child: CustomPaint(
        painter: painter,
        isComplex: true,
        willChange: false,
        child: RepaintBoundary(child: child),
      ),
    );
  }
}

CustomPainter? _motifFor(String id, Color ink) {
  switch (id) {
    case 'dots':
      return _NChatDotsPainter(ink);
    case 'waves':
      return _NChatWavesPainter(ink);
    case 'sakura':
      return _NChatSakuraPainter(ink);
    case 'grid':
      return _NChatGridPainter(ink);
    case 'glow':
      return _NChatGlowPainter(ink);
    default:
      return null;
  }
}

abstract class _NChatMotifPainter extends CustomPainter {
  const _NChatMotifPainter(this.ink);

  final Color ink;

  @override
  bool shouldRepaint(covariant _NChatMotifPainter oldDelegate) =>
      oldDelegate.ink != ink;
}

class _NChatDotsPainter extends _NChatMotifPainter {
  const _NChatDotsPainter(super.ink);

  static const double _step = 30;
  static const double _size = 2;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = ink
      ..strokeWidth = _size
      ..strokeCap = StrokeCap.round;
    final points = <Offset>[];
    var row = 0;
    for (double y = _step * 0.5; y < size.height + _step; y += _step) {
      final startX = row.isEven ? _step * 0.5 : _step;
      for (double x = startX; x < size.width + _step; x += _step) {
        points.add(Offset(x, y));
      }
      row++;
    }
    canvas.drawPoints(ui.PointMode.points, points, paint);
  }
}

class _NChatWavesPainter extends _NChatMotifPainter {
  const _NChatWavesPainter(super.ink);

  static const double _rowStep = 40;
  static const double _half = 78;
  static const double _bow = 16;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path();
    var row = 0;
    for (double y = _rowStep * 0.5; y < size.height + _rowStep; y += _rowStep) {
      var x = -_half;
      var up = row.isEven;
      path.moveTo(x, y);
      while (x < size.width + _half) {
        final nx = x + _half;
        path.quadraticBezierTo(x + _half * 0.5, y + (up ? -_bow : _bow), nx, y);
        x = nx;
        up = !up;
      }
      row++;
    }
    canvas.drawPath(path, paint);
  }
}

class _NChatSakuraPainter extends _NChatMotifPainter {
  const _NChatSakuraPainter(super.ink);

  static const int _seed = 20240517;
  static const double _cell = 104;
  static const double _skip = 0.26;
  static const int _petals = 5;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.fill;
    final random = math.Random(_seed);
    final cols = (size.width / _cell).ceil() + 1;
    final rows = (size.height / _cell).ceil() + 1;
    for (var row = 0; row < rows; row++) {
      for (var col = 0; col < cols; col++) {
        final skip = random.nextDouble() < _skip;
        final dx = (col - 0.5) * _cell + random.nextDouble() * _cell;
        final dy = (row - 0.5) * _cell + random.nextDouble() * _cell;
        final scale = 0.78 + random.nextDouble() * 0.62;
        final angle = random.nextDouble() * math.pi * 2;
        if (skip) continue;
        canvas.save();
        canvas.translate(dx, dy);
        canvas.rotate(angle);
        _paintBlossom(canvas, paint, scale);
        canvas.restore();
      }
    }
  }

  void _paintBlossom(Canvas canvas, Paint paint, double scale) {
    const turn = math.pi * 2 / _petals;
    for (var i = 0; i < _petals; i++) {
      canvas.save();
      canvas.rotate(turn * i);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(0, -5 * scale),
          width: 4.4 * scale,
          height: 7.2 * scale,
        ),
        paint,
      );
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, 1.15 * scale, paint);
  }
}

class _NChatGridPainter extends _NChatMotifPainter {
  const _NChatGridPainter(super.ink);

  static const double _step = 34;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final paint = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    final path = Path();
    for (double x = _step; x < size.width; x += _step) {
      path.moveTo(x, 0);
      path.lineTo(x, size.height);
    }
    for (double y = _step; y < size.height; y += _step) {
      path.moveTo(0, y);
      path.lineTo(size.width, y);
    }
    canvas.drawPath(path, paint);
  }
}

class _NChatGlowPainter extends _NChatMotifPainter {
  const _NChatGlowPainter(super.ink);

  static const List<Offset> _anchors = <Offset>[
    Offset(0.16, 0.13),
    Offset(0.88, 0.39),
    Offset(0.4, 0.87),
  ];

  static const List<double> _spread = <double>[0.66, 0.52, 0.58];

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final span = size.shortestSide;
    final mid = ink.withValues(alpha: ink.a * 0.42);
    final edge = ink.withValues(alpha: 0);
    for (var i = 0; i < _anchors.length; i++) {
      final center = Offset(
        _anchors[i].dx * size.width,
        _anchors[i].dy * size.height,
      );
      final radius = span * _spread[i];
      if (radius <= 0) continue;
      final paint = Paint()
        ..shader = RadialGradient(
          colors: <Color>[ink, mid, edge],
          stops: const <double>[0, 0.52, 1],
        ).createShader(Rect.fromCircle(center: center, radius: radius));
      canvas.drawCircle(center, radius, paint);
    }
  }
}
