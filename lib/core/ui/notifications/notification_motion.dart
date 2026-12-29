part of 'app_notification.dart';

class _NotificationMotion extends StatelessWidget {
  const _NotificationMotion({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  static final _spring = SpringSimulation(
    SpringDescription.withDurationAndBounce(
      duration: const Duration(milliseconds: 260),
      bounce: .10,
    ),
    0,
    1,
    0,
  );

  @override
  Widget build(BuildContext context) {
    if (AppAnimations.disabled(context)) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = animation.value;
        final position = t == 1 ? 1.0 : _spring.x(.32 * t);
        return Opacity(
          opacity: animation.status == AnimationStatus.reverse
              ? t
              : Curves.easeOut.transform(t),
          child: Transform.translate(
            offset: Offset(0, (position - 1) * 24),
            child: Transform.scale(
              alignment: Alignment.topCenter,
              scale: .96 + .04 * position,
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.motion, this.color, this.check) : super(repaint: motion);

  final Animation<double> motion;
  final Color color;
  final bool check;

  @override
  void paint(Canvas canvas, Size size) {
    final progress = const Interval(
      .22,
      1,
      curve: Curves.easeOut,
    ).transform(motion.value);
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2.5;
    void line(Offset a, Offset b, double fraction) {
      if (fraction <= 0) return;
      canvas.drawLine(a, Offset.lerp(a, b, fraction.clamp(0.0, 1.0))!, paint);
    }

    if (check) {
      const joint = Offset(8, 15);
      line(const Offset(3, 10), joint, progress / .36);
      line(joint, const Offset(18, 5), (progress - .36) / .64);
    } else {
      line(const Offset(4, 4), const Offset(16, 16), progress * 2);
      line(const Offset(16, 4), const Offset(4, 16), progress * 2 - 1);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) =>
      motion != oldDelegate.motion ||
      color != oldDelegate.color ||
      check != oldDelegate.check;
}
