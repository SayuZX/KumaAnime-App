part of 'emblem.dart';

class AchievementArt extends StatelessWidget {
  const AchievementArt({
    super.key,
    required this.item,
    required this.label,
    this.size = ProgressArt.tile,
    this.season = '',
    this.collected = false,
  });
  final bool collected;
  final ProgressItem item;
  final String label, season;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (item.rank case final rank?) {
      return NovaRankEmblem(
        rank: rank,
        season: season,
        size: size,
        locked: !collected && !item.completed,
      );
    }
    return _Art(
      label: label,
      size: size,
      locked: !collected && !item.completed,
      painter: _Medallion(item.category, item.rarity),
    );
  }
}

class _Medallion extends CustomPainter {
  const _Medallion(this.category, this.rarity);
  final String category;
  final ProgressRarity rarity;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100);
    final alloy = _Alloy.rarity[rarity.index];
    final rim = alloy.metal();
    final shade = Paint()..color = alloy.dark;
    const center = Offset(50, 42);
    for (final side in [1.0, -1.0]) {
      canvas.save();
      if (side < 0) {
        canvas.translate(100, 0);
        canvas.scale(-1, 1);
      }
      canvas.drawPath(
        _polygon([30, 53, 15, 94, 31, 87, 39, 98, 54, 63]),
        shade,
      );
      canvas.drawPath(_polygon([35, 53, 22, 87, 32, 82, 37, 90, 50, 57]), rim);
      canvas.restore();
    }
    canvas.drawCircle(center, 40, shade);
    canvas.drawCircle(center, 38, rim);
    canvas.drawCircle(center, 33, Paint()..color = _Alloy.enamel);
    canvas.drawCircle(center, 30, alloy.metal(reverse: true));
    final interior = Paint()
      ..shader = RadialGradient(
        center: Alignment.topLeft,
        radius: 1.5,
        colors: [alloy.base, alloy.dark, _Alloy.enamel],
      ).createShader(Rect.fromCircle(center: center, radius: 28));
    canvas.drawCircle(center, 28, interior);
    final ink = Paint()..color = alloy.light;
    final line = Paint()
      ..color = alloy.light
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    void fill(List<double> xy) => canvas.drawPath(_polygon(xy), ink);
    void orb(double x, double y, double radius) =>
        canvas.drawCircle(Offset(x, y), radius, ink);
    switch (category) {
      case 'anime':
        fill([
          29,
          46,
          34,
          26,
          43,
          33,
          57,
          33,
          66,
          26,
          71,
          46,
          63,
          55,
          50,
          60,
          37,
          55,
        ]);
        canvas.drawPath(_polygon([34, 41, 46, 45, 44, 49, 39, 48]), shade);
        canvas.drawPath(_polygon([66, 41, 54, 45, 56, 49, 61, 48]), shade);
        canvas.drawPath(_polygon([46, 52, 54, 52, 50, 56]), shade);
      case 'movie':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            const Rect.fromLTRB(30, 28, 70, 56),
            const Radius.circular(3),
          ),
          line,
        );
        for (final y in [33.0, 51.0]) {
          for (var x = 35.0; x <= 65; x += 6) {
            orb(x, y, 1.5);
          }
        }
        fill([45, 35, 58, 42, 45, 49]);
      case 'manga':
        fill([30, 29, 45, 31, 48, 35, 48, 59, 42, 55, 30, 53]);
        fill([70, 29, 55, 31, 52, 35, 52, 59, 58, 55, 70, 53]);
        canvas.drawPath(_polygon([35, 33, 44, 35, 44, 43, 35, 42]), shade);
        canvas.drawPath(_polygon([56, 38, 65, 34, 65, 48, 56, 51]), shade);
      case 'music':
        fill([41, 31, 64, 24, 64, 47, 60, 47, 60, 34, 45, 39, 45, 53, 41, 53]);
        orb(38, 52, 7);
        orb(57, 46, 7);
      case 'social':
        for (final side in [-1.0, 1.0]) {
          final wing = Path()
            ..moveTo(50, 44)
            ..quadraticBezierTo(50 + side * 23, 13, 50 + side * 21, 38)
            ..lineTo(50 + side * 14, 45)
            ..quadraticBezierTo(50 + side * 15, 66, 50, 49)
            ..close();
          canvas.drawPath(wing, ink);
          canvas.drawCircle(Offset(50 + side * 14, 36), 3, shade);
        }
      case 'community':
        canvas.drawPath(_polygon([50, 28, 35, 53, 65, 53]), line);
        orb(50, 28, 6);
        orb(35, 53, 6);
        orb(65, 53, 6);
        canvas.drawPath(_star(50, 44, 7, 4), ink);
      case 'clan':
        fill([33, 27, 41, 29, 67, 55, 64, 58, 35, 34]);
        fill([67, 27, 59, 29, 33, 55, 36, 58, 65, 34]);
        canvas.drawLine(const Offset(34, 46), const Offset(46, 58), line);
        canvas.drawLine(const Offset(66, 46), const Offset(54, 58), line);
      case 'world':
        canvas.drawCircle(center, 15, line);
        canvas.save();
        canvas.translate(50, 42);
        canvas.rotate(-.48);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 46, height: 12),
          line,
        );
        canvas.restore();
        orb(45, 34, 3);
      case 'event':
        fill([33, 35, 67, 35, 67, 56, 33, 56]);
        canvas.drawRect(const Rect.fromLTRB(48, 35, 52, 56), shade);
        for (final x in [44.0, 56.0]) {
          canvas.drawCircle(Offset(x, 30), 6, line);
        }
      case 'seasonal':
        canvas.drawPath(_star(50, 42, 23, 8, inset: .48), ink);
        canvas.drawPath(_star(50, 42, 15, 8), shade);
        orb(50, 42, 4);
      case 'hidden':
        final moon = Path.combine(
          PathOperation.difference,
          Path()..addOval(Rect.fromCircle(center: center, radius: 18)),
          Path()..addOval(
            Rect.fromCircle(center: const Offset(58, 35), radius: 17),
          ),
        );
        canvas.drawPath(moon, ink);
        canvas.drawPath(_star(58, 35, 9, 4), ink);
      case 'daily' || 'weekly' || 'monthly':
        canvas.drawCircle(center, 17, line);
        canvas.drawLine(center, const Offset(50, 31), line);
        canvas.drawLine(center, const Offset(59, 46), line);
        orb(50, 42, 3);
      default:
        fill([
          29,
          55,
          36,
          27,
          44,
          27,
          58,
          45,
          62,
          27,
          71,
          27,
          64,
          57,
          56,
          57,
          42,
          39,
          38,
          55,
        ]);
    }
    canvas.drawPath(_star(23, 18, 7, 4), Paint()..color = _Alloy.white);
    canvas.drawPath(_star(72, 68, 4, 4), ink);
  }

  @override
  bool shouldRepaint(_Medallion old) =>
      old.category != category || old.rarity != rarity;
}
