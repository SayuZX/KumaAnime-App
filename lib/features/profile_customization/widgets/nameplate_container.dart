import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// Observe short taps without competing with navigation, selection or scrolling.
class NameplateContainer extends StatefulWidget {
  const NameplateContainer({
    super.key,
    required this.child,
    this.art,
    this.onReplay,
  });
  final Widget child;
  final Widget? art;
  final VoidCallback? onReplay;

  @override
  State<NameplateContainer> createState() => _NameplateContainerState();
}

class _NameplateContainerState extends State<NameplateContainer> {
  PointerDownEvent? _down;

  void _move(PointerMoveEvent event) {
    if (_down case final down?) {
      if ((event.position - down.position).distanceSquared >
          kTouchSlop * kTouchSlop) {
        _down = null;
      }
    }
  }

  void _up(PointerUpEvent event) {
    final down = _down;
    _down = null;
    if (down != null &&
        event.pointer == down.pointer &&
        event.timeStamp - down.timeStamp < kLongPressTimeout) {
      widget.onReplay?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final interactive = widget.onReplay != null;
    return Listener(
      behavior: interactive
          ? HitTestBehavior.translucent
          : HitTestBehavior.deferToChild,
      onPointerDown: interactive ? (event) => _down = event : null,
      onPointerMove: interactive ? _move : null,
      onPointerUp: interactive ? _up : null,
      onPointerCancel: interactive ? (_) => _down = null : null,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (widget.art case final art?)
            Positioned.fill(
              child: IgnorePointer(child: RepaintBoundary(child: art)),
            ),
          KeyedSubtree(key: const ValueKey('identity'), child: widget.child),
        ],
      ),
    );
  }
}
