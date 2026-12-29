import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// The tail paints into the row gutter so the text edge stays fixed throughout
/// a run. Only the sender's side of a run has joined corners.
class MessageBubbleSurface extends StatelessWidget {
  const MessageBubbleSurface({
    super.key,
    required this.mine,
    required this.joinedAbove,
    required this.showTail,
    required this.selected,
    required this.padding,
    required this.child,
    this.edgeToEdge = false,
  });

  final bool mine;
  final bool joinedAbove;
  final bool showTail;
  final bool selected;
  final EdgeInsetsGeometry padding;
  final Widget child;
  final bool edgeToEdge;

  @override
  Widget build(BuildContext context) {
    final look = NChatLook.of(context);
    final bubble = look.bubble(mine);
    final corner = Radius.circular(look.radius);
    final small = Radius.circular(
      NChatTokens.joinedRadius.clamp(0.0, look.radius),
    );
    final right = mine == (Directionality.of(context) == TextDirection.ltr);
    final top = joinedAbove ? small : corner;
    final bottom = showTail ? corner : small;
    final radius = BorderRadius.only(
      topLeft: right ? corner : top,
      topRight: right ? top : corner,
      bottomLeft: right ? corner : bottom,
      bottomRight: right ? bottom : corner,
    );
    if (edgeToEdge) {
      final fill = bubble.decoration(radius);
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: fill.color,
          gradient: fill.gradient,
          borderRadius: radius,
          boxShadow: fill.boxShadow,
        ),
        foregroundDecoration: selected
            ? BoxDecoration(color: look.accent.withValues(alpha: .25), borderRadius: radius)
            : null,
        child: child,
      );
    }
    return CustomPaint(
      painter: showTail && look.showTail
          ? _BubblePainter(right: right, fill: bubble.fill, radius: look.radius)
          : null,
      child: AnimatedContainer(
        duration:
            MediaQuery.disableAnimationsOf(context) || NChatTokens.reduceMotion
            ? Duration.zero
            : NChatTokens.fast,
        padding: padding,
        decoration: selected
            ? bubble
                  .decoration(radius)
                  .copyWith(border: Border.all(color: look.accent, width: 1.5))
            : bubble.decoration(radius),
        child: child,
      ),
    );
  }
}

class _BubblePainter extends CustomPainter {
  const _BubblePainter({
    required this.right,
    required this.fill,
    required this.radius,
  });
  final bool right;
  final Color fill;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final r = radius.clamp(0.0, size.shortestSide / 2);
    final w = size.width;
    final h = size.height;
    if (!right) {
      canvas.save();
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    final path = Path()
      ..moveTo(w - r, h)
      ..lineTo(w, h - r)
      ..cubicTo(
        w,
        h - NChatTokens.bubbleTailRadius.clamp(0.0, r),
        w + 2,
        h - 3,
        w + 5,
        h - 1,
      )
      ..quadraticBezierTo(w + 7, h + .5, w - r, h)
      ..close();
    canvas.drawPath(path, Paint()..color = fill);
    if (!right) canvas.restore();
  }

  @override
  bool shouldRepaint(_BubblePainter oldDelegate) =>
      right != oldDelegate.right ||
      fill != oldDelegate.fill ||
      radius != oldDelegate.radius;
}
