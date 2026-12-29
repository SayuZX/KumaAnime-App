import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

class NChatCelebration extends StatefulWidget {
  final Widget child;

  const NChatCelebration({super.key, required this.child});

  @override
  State<NChatCelebration> createState() => _NChatCelebrationState();
}

class _NChatCelebrationState extends State<NChatCelebration>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  final List<_Confetto> _pieces = [];
  final _random = Random();

  static const _palette = [
    Color(0xFFE50914),
    Color(0xFFFFC107),
    Color(0xFF2196F3),
    Color(0xFF4CAF50),
    Color(0xFF9C27B0),
    Color(0xFFFF4081),
  ];

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2600),
    )..addListener(_tick);
    if (!AppAnimations.reduce) {
      _spawn();
      _controller.forward();
    }
  }

  void _spawn() {
    for (var i = 0; i < 90; i++) {
      _pieces.add(_Confetto(
        x: 0.5 + (_random.nextDouble() - 0.5) * 0.2,
        y: 0.34,
        vx: (_random.nextDouble() - 0.5) * 0.9,
        vy: -0.5 - _random.nextDouble() * 0.7,
        size: 6 + _random.nextDouble() * 8,
        color: _palette[_random.nextInt(_palette.length)],
        rotation: _random.nextDouble() * pi * 2,
        spin: (_random.nextDouble() - 0.5) * 0.4,
      ));
    }
  }

  void _tick() {
    const dt = 1 / 60.0;
    for (final p in _pieces) {
      p.vy += 1.6 * dt;
      p.x += p.vx * dt;
      p.y += p.vy * dt;
      p.rotation += p.spin;
    }
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        widget.child,
        if (_controller.isAnimating)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                painter: _ConfettiPainter(_pieces, 1 - _controller.value),
              ),
            ),
          ),
      ],
    );
  }
}

class _Confetto {
  double x;
  double y;
  double vx;
  double vy;
  double size;
  Color color;
  double rotation;
  double spin;

  _Confetto({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.size,
    required this.color,
    required this.rotation,
    required this.spin,
  });
}

class _ConfettiPainter extends CustomPainter {
  final List<_Confetto> pieces;
  final double opacity;

  _ConfettiPainter(this.pieces, this.opacity);

  @override
  void paint(Canvas canvas, Size size) {
    for (final p in pieces) {
      final paint = Paint()
        ..color = p.color.withValues(alpha: opacity.clamp(0.0, 1.0));
      canvas.save();
      canvas.translate(p.x * size.width, p.y * size.height);
      canvas.rotate(p.rotation);
      canvas.drawRect(
        Rect.fromCenter(
            center: Offset.zero, width: p.size, height: p.size * 0.5),
        paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _ConfettiPainter oldDelegate) => true;
}
