import 'dart:math';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'package:kumaanime/core/ui/ui.dart';

class ThemeTransition {
  static final boundaryKey = GlobalKey();
  static bool _running = false;
  static int _request = 0;

  static Future<void> run(
    BuildContext originContext,
    Future<void> Function() switchTheme,
  ) async {
    final request = ++_request;
    final boundary =
        boundaryKey.currentContext?.findRenderObject()
            as RenderRepaintBoundary?;
    final overlay = Overlay.maybeOf(originContext, rootOverlay: true);
    if (_running ||
        boundary == null ||
        overlay == null ||
        AppAnimations.reduce ||
        MediaQuery.disableAnimationsOf(originContext)) {
      await switchTheme();
      return;
    }

    Offset origin;
    Size screenSize;
    double pixelRatio;
    try {
      screenSize = MediaQuery.of(originContext).size;
      pixelRatio = min(
        min(View.of(originContext).devicePixelRatio, 1.5),
        sqrt(3000000 / (screenSize.width * screenSize.height)),
      );
      final box = originContext.findRenderObject() as RenderBox?;
      origin = (box != null && box.attached)
          ? box.localToGlobal(box.size.center(Offset.zero))
          : screenSize.center(Offset.zero);
    } catch (_) {
      await switchTheme();
      return;
    }

    _running = true;

    ui.Image? image;
    try {
      image = await boundary.toImage(pixelRatio: pixelRatio);
    } catch (_) {
      image = null;
    }

    if (request != _request || !overlay.mounted) {
      image?.dispose();
      _running = false;
      return;
    }
    if (image == null) {
      _running = false;
      await switchTheme();
      return;
    }

    final maxRadius = [
      origin.distance,
      (origin - Offset(screenSize.width, 0)).distance,
      (origin - Offset(0, screenSize.height)).distance,
      (origin - Offset(screenSize.width, screenSize.height)).distance,
    ].reduce(max);

    final controller = AnimationController(
      vsync: _TransitionTicker(),
      duration: AppAnimations.slow,
    );
    final animation = controller.drive(
      CurveTween(curve: Curves.easeInOutCubic),
    );

    final capturedImage = image;
    final entry = OverlayEntry(
      builder: (context) => IgnorePointer(
        child: CustomPaint(
          size: Size.infinite,
          painter: _RevealPainter(
            image: capturedImage,
            progress: animation,
            origin: origin,
            maxRadius: maxRadius,
          ),
        ),
      ),
    );

    overlay.insert(entry);

    try {
      await switchTheme();
      await SchedulerBinding.instance.endOfFrame;
      await controller.forward();
    } finally {
      entry.remove();
      entry.dispose();
      controller.dispose();
      capturedImage.dispose();
      _running = false;
    }
  }
}

class _TransitionTicker extends TickerProvider {
  @override
  Ticker createTicker(TickerCallback onTick) => Ticker(onTick);
}

class _RevealPainter extends CustomPainter {
  final ui.Image image;
  final Animation<double> progress;
  final Offset origin;
  final double maxRadius;

  _RevealPainter({
    required this.image,
    required this.progress,
    required this.origin,
    required this.maxRadius,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = maxRadius * progress.value;
    final mask = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: radius));
    canvas.clipPath(mask);
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.low,
    );
  }

  @override
  bool shouldRepaint(covariant _RevealPainter old) =>
      old.progress != progress ||
      old.image != image ||
      old.origin != origin ||
      old.maxRadius != maxRadius;
}
