import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../progress_state.dart';

part 'medallion.dart';

/// Enamel, shadow and reflected light are artwork pigments, not UI foregrounds.
class _Alloy {
  const _Alloy(this.base, this.dark, this.light);
  final Color base, dark, light;
  static const bronze = _Alloy(
    Color(0xffd5824d),
    Color(0xff542a26),
    Color(0xffffe0ac),
  );
  static const silver = _Alloy(
    Color(0xffadc3de),
    Color(0xff283951),
    Color(0xfff8fcff),
  );
  static const gold = _Alloy(
    Color(0xffffb638),
    Color(0xff77410b),
    Color(0xfffff8b0),
  );
  static const platinum = _Alloy(
    Color(0xff49d8c7),
    Color(0xff04445a),
    Color(0xffd9fff9),
  );
  static const diamond = _Alloy(
    Color(0xff54beff),
    Color(0xff173186),
    Color(0xffd4fbff),
  );
  static const master = _Alloy(
    Color(0xffad7dff),
    Color(0xff3b116d),
    Color(0xfff4daff),
  );
  static const grandmaster = _Alloy(
    Color(0xffff586f),
    Color(0xff610a35),
    Color(0xffffe2be),
  );
  static const celestial = _Alloy(
    Color(0xff8181ff),
    Color(0xff191c73),
    Color(0xff9bfff6),
  );
  static const legend = _Alloy(
    Color(0xffffd569),
    Color(0xff651955),
    Color(0xfffff8dd),
  );
  static const ranks = [
    bronze,
    silver,
    gold,
    platinum,
    diamond,
    master,
    grandmaster,
    celestial,
    legend,
  ];
  static const rarity = [silver, platinum, diamond, master, gold, grandmaster];
  static const enamel = Color(0xff141931);
  static const white = Color(0xffffffff);

  Paint metal({bool reverse = false}) => Paint()
    ..shader = LinearGradient(
      begin: reverse ? Alignment.topRight : Alignment.topLeft,
      end: reverse ? Alignment.bottomLeft : Alignment.bottomRight,
      colors: [light, base, light, dark, base, light, dark],
      stops: const [0, .25, .36, .54, .67, .8, 1],
    ).createShader(const Rect.fromLTWH(5, 5, 90, 90));
}

abstract final class ProgressArt {
  static const micro = AppIconSize.action;
  static const badge = AppIconSize.illustration;
  static const tile = AppSpacing.touchTarget + AppSpacing.sm;
  static const profile = AppSpacing.touchTarget + AppSpacing.xxxl;
  static const hero = AppSpacing.touchTarget * 2.5;
  static const reveal = AppSpacing.touchTarget * 3;
  static Color rankTint(NovaRank rank) => _Alloy.ranks[rank.index].base;
  static Color rarityTint(ProgressRarity rarity) =>
      _Alloy.rarity[rarity.index].base;
}

class NovaRankEmblem extends StatelessWidget {
  const NovaRankEmblem({
    super.key,
    required this.rank,
    this.size = ProgressArt.tile,
    this.season = '',
    this.animate = false,
    this.locked = false,
  });
  final NovaRank rank;
  final String season;
  final double size;
  final bool animate, locked;

  @override
  Widget build(BuildContext context) {
    final image = _Art(
      label: rank.title,
      size: size,
      locked: locked,
      painter: _Insignia(rank, season),
    );
    if (!animate || AppAnimations.disabled(context)) return image;
    return TweenAnimationBuilder<double>(
      key: ValueKey((rank, season)),
      tween: Tween(begin: 0, end: 1),
      duration: AppAnimations.slow * 2,
      curve: Curves.easeOutBack,
      child: image,
      builder: (_, t, child) => Transform.rotate(
        angle: (1 - t) * -.15,
        child: Transform.scale(scale: .72 + t * .28, child: child),
      ),
    );
  }
}

class _Art extends StatelessWidget {
  const _Art({
    required this.label,
    required this.size,
    required this.locked,
    required this.painter,
  });
  final String label;
  final double size;
  final bool locked;
  final CustomPainter painter;

  @override
  Widget build(BuildContext context) {
    Widget image = CustomPaint(size: Size.square(size), painter: painter);
    if (locked) {
      image = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          .213,
          .715,
          .072,
          0,
          0,
          .213,
          .715,
          .072,
          0,
          0,
          .213,
          .715,
          .072,
          0,
          0,
          0,
          0,
          0,
          .63,
          0,
        ]),
        child: image,
      );
    }
    return Semantics(
      image: true,
      label: label,
      child: RepaintBoundary(child: image),
    );
  }
}

Path _polygon(List<double> xy) {
  final path = Path()..moveTo(xy[0], xy[1]);
  for (var i = 2; i < xy.length; i += 2) {
    path.lineTo(xy[i], xy[i + 1]);
  }
  return path..close();
}

Path _star(
  double x,
  double y,
  double radius,
  int points, {
  double inset = .38,
}) {
  final path = Path();
  for (var i = 0; i < points * 2; i++) {
    final angle = math.pi * (i / points - .5);
    final length = i.isEven ? radius : radius * inset;
    final dx = x + math.cos(angle) * length;
    final dy = y + math.sin(angle) * length;
    if (i == 0) {
      path.moveTo(dx, dy);
    } else {
      path.lineTo(dx, dy);
    }
  }
  return path..close();
}

class _Insignia extends CustomPainter {
  const _Insignia(this.rank, this.season);
  final NovaRank rank;
  final String season;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final tier = rank.index;
    final alloy = _Alloy.ranks[tier];
    final metal = alloy.metal();
    final shadow = Paint()..color = alloy.dark;
    final light = Paint()..color = alloy.light;
    final enamel = Paint()..color = _Alloy.enamel;
    const center = Offset(50, 50);
    if (season.isNotEmpty || tier >= 7) {
      final variation = season.codeUnits.fold(0, (sum, c) => sum + c) % 4;
      canvas.save();
      canvas.translate(50, 50);
      canvas.rotate((variation - 1.5) * .24);
      final halo = alloy.metal()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2;
      canvas.drawOval(
        Rect.fromCenter(center: Offset.zero, width: 92, height: 80),
        halo,
      );
      for (final side in [-1.0, 1.0]) {
        canvas.drawPath(_star(42 * side, -16 * side, 6, 4), metal);
      }
      canvas.restore();
    }
    for (final side in [1.0, -1.0]) {
      canvas.save();
      if (side < 0) {
        canvas.translate(100, 0);
        canvas.scale(-1, 1);
      }
      final feathers = 1 + tier ~/ 2;
      for (var i = feathers - 1; i >= 0; i--) {
        final x = 16.0 - tier * 1.75 + i * 2.5;
        final y = 35.0 - tier * 2 + i * 10;
        final wing = _polygon([x, y, 37, y + 11, 42, 78, x + 6, y + 18]);
        canvas.drawPath(wing.shift(const Offset(0, 2)), shadow);
        canvas.drawPath(wing, metal);
        canvas.drawPath(_polygon([x, y, 34, y + 12, 36, y + 19]), light);
        canvas.drawPath(
          _polygon([x + 3, y + 9, 40, y + 28, 31, y + 28]),
          shadow,
        );
      }
      canvas.restore();
    }
    final crown = tier >= 5;
    if (crown) {
      canvas.drawPath(
        _polygon([23, 10, 39, 20, 50, 1, 61, 20, 77, 10, 70, 37, 30, 37]),
        metal,
      );
      canvas.drawPath(_polygon([50, 6, 56, 18, 50, 25, 44, 18]), shadow);
      canvas.drawPath(_polygon([50, 8, 54, 18, 50, 22]), light);
    }
    final top = crown ? 17.0 : 11.0;
    final outline = switch (rank) {
      NovaRank.bronze || NovaRank.silver => _polygon([
        50,
        top,
        80,
        25,
        74,
        69,
        50,
        93,
        26,
        69,
        20,
        25,
      ]),
      NovaRank.gold || NovaRank.platinum => _polygon([
        50,
        top,
        68,
        17,
        82,
        33,
        78,
        63,
        50,
        94,
        22,
        63,
        18,
        33,
        32,
        17,
      ]),
      _ => _polygon([
        50,
        top,
        80,
        29,
        85,
        51,
        69,
        73,
        50,
        96,
        31,
        73,
        15,
        51,
        20,
        29,
      ]),
    };
    canvas.drawPath(outline.shift(const Offset(0, 3)), shadow);
    canvas.drawPath(outline, metal);
    canvas.save();
    canvas.translate(50, 50);
    for (final layer in [
      (.89, shadow),
      (.84, alloy.metal(reverse: true)),
      (.74, enamel),
    ]) {
      canvas.save();
      canvas.scale(layer.$1);
      canvas.translate(-50, -50);
      canvas.drawPath(outline, layer.$2);
      canvas.restore();
    }
    canvas.restore();
    final crystal = _polygon([50, 25, 70, 42, 62, 65, 50, 77, 38, 65, 30, 42]);
    canvas.drawPath(crystal, Paint()..color = alloy.base);
    canvas.drawPath(_polygon([50, 25, 50, 52, 30, 42]), light);
    canvas.drawPath(_polygon([50, 52, 70, 42, 62, 65, 50, 77]), shadow);
    canvas.drawPath(
      _polygon([30, 42, 50, 52, 50, 77]),
      Paint()..color = alloy.dark.withValues(alpha: .46),
    );
    final nova = _star(
      center.dx,
      center.dy,
      19,
      tier.isOdd ? 6 : 4,
      inset: .43,
    );
    canvas.drawPath(nova.shift(const Offset(0, 2)), shadow);
    canvas.drawPath(nova, Paint()..color = _Alloy.white);
    canvas.drawPath(
      _polygon([50, 41, 56, 50, 50, 59, 44, 50]),
      tier >= 7 ? _Alloy.gold.metal() : metal,
    );
    if (size.width >= ProgressArt.tile) {
      canvas.drawPath(_star(24, 30, 6, 4), Paint()..color = _Alloy.white);
      if (tier >= 3) canvas.drawPath(_star(70, 68, 4, 4), light);
    }
  }

  @override
  bool shouldRepaint(_Insignia old) => old.rank != rank || old.season != season;
}
