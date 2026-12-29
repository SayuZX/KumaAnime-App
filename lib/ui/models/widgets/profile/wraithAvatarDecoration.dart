import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// The original artwork stays fixed; only its masks and violet energy animate.
class WraithAvatarDecoration extends StatefulWidget {
  static const id = 'wraith';
  static const assetPath =
      'assets/img/profile_decorations/kuma_wraith_frame_v1.webp';
  static const cycle = Duration(seconds: 3);

  final Widget child;
  final double size;
  final bool animated;

  const WraithAvatarDecoration({
    super.key,
    required this.child,
    required this.size,
    this.animated = true,
  });

  @override
  State<WraithAvatarDecoration> createState() => _WraithAvatarDecorationState();
}

class _WraithAvatarDecorationState extends State<WraithAvatarDecoration>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  AnimationController? _motion;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(covariant WraithAvatarDecoration oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncMotion();
    if (mounted) setState(() {});
  }

  void _syncMotion() {
    final reducedMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (!widget.animated || reducedMotion) {
      _motion?.dispose();
      _motion = null;
      return;
    }
    final run = _foreground && TickerMode.valuesOf(context).enabled;
    if (run) {
      _motion ??= AnimationController(
        vsync: this,
        duration: WraithAvatarDecoration.cycle,
      );
      if (!_motion!.isAnimating && !_motion!.isCompleted) _motion!.forward();
    } else {
      _motion?.stop();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _motion?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final extent = widget.size;
    final dpr = MediaQuery.maybeOf(context)?.devicePixelRatio ?? 1;
    final decodeSize = ((extent * dpr / 64).ceil() * 64)
        .clamp(64, 1254)
        .toInt();
    // All layers resolve to the same cached image. No replacement raster or
    // video is needed, including for small avatars in lists.
    Widget artwork({Key? key}) => Image.asset(
      WraithAvatarDecoration.assetPath,
      key: key,
      width: extent,
      height: extent,
      fit: BoxFit.contain,
      cacheWidth: decodeSize,
      cacheHeight: decodeSize,
      filterQuality: FilterQuality.medium,
      excludeFromSemantics: true,
    );
    if (_motion == null) {
      return SizedBox.square(
        dimension: widget.size,
        child: Stack(
          fit: StackFit.expand,
          clipBehavior: Clip.hardEdge,
          children: [
            RepaintBoundary(child: widget.child),
            IgnorePointer(
              child: RepaintBoundary(
                child: artwork(key: const ValueKey('wraith-artwork')),
              ),
            ),
          ],
        ),
      );
    }
    Widget region(_ArtRegion region, {Key? key}) => ClipPath(
      clipper: _ArtClipper(region),
      child: artwork(key: key),
    );
    Widget bloom(_ArtRegion part) => RepaintBoundary(
      child: ImageFiltered(
        imageFilter: ui.ImageFilter.blur(
          sigmaX: extent * 0.015,
          sigmaY: extent * 0.015,
        ),
        child: ColorFiltered(
          // Isolate blue-violet pigment (B - G), not white bone or black
          // feathers. Transparent black also maps to transparent output.
          colorFilter: const ColorFilter.matrix([
            0,
            0,
            0,
            0,
            153,
            0,
            0,
            0,
            0,
            85,
            0,
            0,
            0,
            0,
            255,
            0,
            -5,
            5,
            0,
            -42,
          ]),
          child: region(part),
        ),
      ),
    );

    final fixedFrame = RepaintBoundary(
      key: const ValueKey('wraith-stationary-frame'),
      child: region(_ArtRegion.frame, key: const ValueKey('wraith-artwork')),
    );
    final violetFrame = bloom(_ArtRegion.frame);
    final largeSkull = RepaintBoundary(child: region(_ArtRegion.largeSkull));
    final smallSkull = RepaintBoundary(child: region(_ArtRegion.smallSkull));
    final largeGlow = bloom(_ArtRegion.largeSkull);
    final smallGlow = bloom(_ArtRegion.smallSkull);

    return SizedBox.square(
      dimension: widget.size,
      child: Stack(
        clipBehavior: Clip.hardEdge,
        children: [
          Positioned.fill(child: RepaintBoundary(child: widget.child)),
          Positioned(
            left: 0,
            top: 0,
            width: extent,
            height: extent,
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _motion!,
                  child: fixedFrame,
                  builder: (context, frame) {
                    final phase = _motion!.value * math.pi * 2;
                    final pulse = 0.5 - 0.5 * math.cos(phase * 2);
                    // Separate, offset nods, with the ring never transformed.
                    final largeNod = math.sin(phase);
                    final smallNod = math.sin(phase + 0.7) - math.sin(0.7);
                    Widget skull({
                      required bool large,
                      required Widget art,
                      required Widget glow,
                    }) {
                      final nod = large ? largeNod : smallNod;
                      final pivot = large
                          ? const Offset(1010, 432)
                          : const Offset(190, 864);
                      final matrix = Matrix4.identity()
                        ..translateByDouble(
                          0,
                          nod * extent * (large ? -0.007 : 0.004),
                          0,
                          1,
                        )
                        ..translateByDouble(
                          pivot.dx / 1254 * extent,
                          pivot.dy / 1254 * extent,
                          0,
                          1,
                        )
                        ..rotateZ(nod * (large ? 0.055 : -0.070))
                        ..scaleByDouble(
                          1.0 - nod * 0.015,
                          1.0 + nod * 0.008,
                          1,
                          1,
                        )
                        ..translateByDouble(
                          -pivot.dx / 1254 * extent,
                          -pivot.dy / 1254 * extent,
                          0,
                          1,
                        );
                      return Transform(
                        key: ValueKey(
                          large ? 'wraith-skull-large' : 'wraith-skull-small',
                        ),
                        transform: matrix,
                        child: Stack(
                          fit: StackFit.expand,
                          clipBehavior: Clip.none,
                          children: [
                            art,
                            Opacity(opacity: 0.35 + pulse * 0.55, child: glow),
                            CustomPaint(
                              painter: _EyeFlarePainter(
                                phase: phase,
                                large: large,
                              ),
                            ),
                          ],
                        ),
                      );
                    }

                    return Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        // Dark sockets cover the tiny space revealed by a nod.
                        const CustomPaint(painter: _SkullSocketPainter()),
                        frame!,
                        Opacity(
                          opacity: 0.20 + pulse * 0.65,
                          child: violetFrame,
                        ),
                        skull(large: true, art: largeSkull, glow: largeGlow),
                        skull(large: false, art: smallSkull, glow: smallGlow),
                        CustomPaint(painter: _VioletEnergyPainter(phase)),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

enum _ArtRegion { frame, largeSkull, smallSkull }

// Contours are authored in the original 1254px image coordinate system. The
// feather ring and hanging charms are deliberately outside both mask paths.
final Path _largeSkullPath = Path()
  ..moveTo(866, 221)
  ..cubicTo(838, 192, 844, 155, 866, 136)
  ..cubicTo(897, 110, 938, 126, 949, 156)
  ..lineTo(959, 177)
  ..cubicTo(1017, 190, 1094, 231, 1138, 271)
  ..cubicTo(1166, 250, 1193, 262, 1200, 295)
  ..cubicTo(1208, 329, 1188, 358, 1151, 367)
  ..cubicTo(1155, 411, 1151, 451, 1123, 481)
  ..cubicTo(1095, 454, 1050, 520, 1016, 573)
  ..lineTo(1003, 533)
  ..lineTo(969, 572)
  ..cubicTo(961, 526, 932, 507, 933, 460)
  ..lineTo(930, 416)
  ..cubicTo(913, 382, 886, 394, 876, 365)
  ..cubicTo(850, 356, 839, 325, 828, 309)
  ..lineTo(821, 294)
  ..cubicTo(833, 264, 851, 244, 866, 221)
  ..close();

final Path _smallSkullPath = Path()
  ..moveTo(103, 766)
  ..cubicTo(73, 744, 41, 761, 39, 797)
  ..cubicTo(34, 822, 49, 843, 80, 837)
  ..cubicTo(78, 872, 87, 904, 113, 915)
  ..cubicTo(133, 917, 158, 944, 190, 947)
  ..lineTo(211, 935)
  ..cubicTo(224, 960, 241, 939, 239, 912)
  ..cubicTo(244, 881, 282, 861, 277, 824)
  ..cubicTo(276, 802, 265, 785, 258, 775)
  ..cubicTo(279, 754, 258, 711, 237, 708)
  ..cubicTo(214, 700, 204, 715, 198, 738)
  ..cubicTo(162, 727, 126, 743, 103, 766)
  ..close();

class _ArtClipper extends CustomClipper<Path> {
  final _ArtRegion region;
  const _ArtClipper(this.region);

  @override
  Path getClip(Size size) {
    final Path path;
    switch (region) {
      case _ArtRegion.largeSkull:
        path = _largeSkullPath;
      case _ArtRegion.smallSkull:
        path = _smallSkullPath;
      case _ArtRegion.frame:
        path = Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(const Rect.fromLTWH(0, 0, 1254, 1254))
          ..addPath(_largeSkullPath, Offset.zero)
          ..addPath(_smallSkullPath, Offset.zero);
    }
    return path.transform(
      (Matrix4.diagonal3Values(
        size.width / 1254,
        size.height / 1254,
        1,
      )).storage,
    );
  }

  @override
  bool shouldReclip(_ArtClipper oldClipper) => oldClipper.region != region;
}

class _SkullSocketPainter extends CustomPainter {
  const _SkullSocketPainter();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1254, size.height / 1254);
    final paint = Paint()..color = const Color(0xFF171820);
    canvas.drawPath(_largeSkullPath, paint);
    canvas.drawPath(_smallSkullPath, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SkullSocketPainter oldDelegate) => false;
}

void _glow(Canvas canvas, Offset center, double radius, double strength) {
  canvas.drawCircle(
    center,
    radius,
    Paint()
      ..shader = ui.Gradient.radial(
        center,
        radius,
        [
          const Color(0xFFE1CFFF).withValues(alpha: strength * 0.85),
          const Color(0xFFA16CFF).withValues(alpha: strength * 0.65),
          const Color(0xFF763BFF).withValues(alpha: 0),
        ],
        [0, 0.24, 1],
      ),
  );
}

class _EyeFlarePainter extends CustomPainter {
  final double phase;
  final bool large;
  const _EyeFlarePainter({required this.phase, required this.large});

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1254, size.height / 1254);
    final flare = math
        .pow(0.5 - 0.5 * math.cos(phase * 2 + (large ? 0 : 0.8)), 3)
        .toDouble();
    final eyes = large
        ? const [Offset(944, 330), Offset(1090, 398)]
        : const [Offset(140, 856), Offset(233, 830)];
    for (final eye in eyes) {
      _glow(canvas, eye, large ? 44 : 27, 0.16 + flare * 0.72);
      // A short spectral lick comes out of each eye only at the pulse peak.
      final trail = Path()
        ..moveTo(eye.dx, eye.dy)
        ..cubicTo(
          eye.dx - 12,
          eye.dy - 8,
          eye.dx + 8,
          eye.dy - 26 - flare * 14,
          eye.dx - 15,
          eye.dy - 38 - flare * 18,
        );
      canvas.drawPath(
        trail,
        Paint()
          ..color = const Color(0xFFBD96FF).withValues(alpha: flare * 0.65)
          ..style = PaintingStyle.stroke
          ..strokeWidth = large ? 3.5 : 2.5
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2.5),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EyeFlarePainter oldDelegate) =>
      oldDelegate.phase != phase || oldDelegate.large != large;
}

class _VioletEnergyPainter extends CustomPainter {
  final double phase;
  const _VioletEnergyPainter(this.phase);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 1254, size.height / 1254);

    // Wisps follow existing violet smoke. The drawing itself never drifts.
    final wisps = [
      Path()
        ..moveTo(118, 373)
        ..cubicTo(31, 266, 226, 257, 255, 204),
      Path()
        ..moveTo(662, 148)
        ..cubicTo(602, 12, 711, 23, 737, 94),
      Path()
        ..moveTo(951, 918)
        ..cubicTo(883, 864, 1027, 817, 1060, 724),
      Path()
        ..moveTo(310, 887)
        ..cubicTo(331, 976, 485, 907, 480, 1001),
      Path()
        ..moveTo(644, 1150)
        ..cubicTo(725, 1221, 843, 1112, 911, 1118),
    ];
    for (var i = 0; i < wisps.length; i++) {
      final travel = (phase / (math.pi * 2) + i * 0.19) % 1;
      final strength = math.sin(math.pi * travel);
      final metric = wisps[i].computeMetrics().first;
      final segment = metric.extractPath(
        metric.length * math.max(0, travel - 0.20),
        metric.length * travel,
      );
      canvas.drawPath(
        segment,
        Paint()
          ..color = const Color(0xFF8E58FF).withValues(alpha: strength * 0.6)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 12
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8),
      );
      canvas.drawPath(
        segment,
        Paint()
          ..color = const Color(0xFFD2B7FF).withValues(alpha: strength * 0.68)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeCap = StrokeCap.round,
      );
    }

    // A sparse, deterministic particle loop outside the photo's clear center.
    for (var i = 0; i < 16; i++) {
      final life = (phase / (math.pi * 2) + i * 0.61803398875) % 1;
      final strength = math.pow(math.sin(math.pi * life), 2).toDouble();
      final angle = i * 2.39996322973;
      final radius = 506 + life * (50 + i % 3 * 15);
      final center = Offset(
        627 + math.cos(angle) * radius + math.sin(life * math.pi) * 13,
        627 + math.sin(angle) * radius - life * 38,
      );
      _glow(canvas, center, 13 + i % 3 * 3, strength * 0.72);
      canvas.drawCircle(
        center,
        1.6 + i % 3 * 0.65,
        Paint()
          ..color = const Color(0xFFECDDFF).withValues(alpha: strength * 0.9),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_VioletEnergyPainter oldDelegate) =>
      oldDelegate.phase != phase;
}
