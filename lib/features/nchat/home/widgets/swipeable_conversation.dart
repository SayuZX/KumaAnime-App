import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

enum SwipeSlot { start, startFull, end, endFull }

SwipeSlot? swipeSlot(double logicalDx, double width) {
  final distance = logicalDx.abs();
  if (width <= 0 || distance < (width * .20).clamp(48, 80)) return null;
  final full = distance >= (width * .57).clamp(112, 264);
  if (logicalDx > 0) return full ? SwipeSlot.startFull : SwipeSlot.start;
  return full ? SwipeSlot.endFull : SwipeSlot.end;
}

class SwipeableConversation extends StatefulWidget {
  const SwipeableConversation({
    super.key,
    required this.actions,
    required this.child,
    required this.haptics,
  });
  final Map<SwipeSlot, NChatSwipeAction> actions;
  final bool haptics;
  final Widget child;

  @override
  State<SwipeableConversation> createState() => _SwipeableConversationState();
}

class _SwipeableConversationState extends State<SwipeableConversation>
    with SingleTickerProviderStateMixin {
  late final _drag = AnimationController.unbounded(vsync: this);
  SwipeSlot? _armed;
  bool _ignore = false;
  double _closing = 0;

  @override
  void dispose() {
    _drag.dispose();
    super.dispose();
  }

  void _settle() {
    _armed = null;
    _closing = _drag.value.sign;
    if (_drag.value == 0 ||
        MediaQuery.disableAnimationsOf(context) ||
        NChatTokens.reduceMotion) {
      _drag.value = 0;
      return;
    }
    _drag.animateWith(
      SpringSimulation(
        const SpringDescription(mass: 1, stiffness: 460, damping: 39),
        _drag.value,
        0,
        0,
        snapToEnd: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final sign = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    final edge = MediaQuery.systemGestureInsetsOf(context);
    final view = View.of(context);
    final screenWidth = view.physicalSize.width / view.devicePixelRatio;
    return Semantics(
      customSemanticsActions: {
        for (final a in widget.actions.values)
          CustomSemanticsAction(label: a.label): a.onTap,
      },
      child: LayoutBuilder(
        builder: (context, bounds) {
          final width = bounds.maxWidth;
          return Listener(
            // A drag that already won the arena ends on both up and cancel.
            // Disarm it before the recognizer receives a pointer cancellation.
            onPointerCancel: (_) {
              _ignore = true;
              _settle();
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragStart: (e) {
                final x = e.globalPosition.dx;
                _ignore =
                    x < edge.left.clamp(20, double.infinity) ||
                    x > screenWidth - edge.right.clamp(20, double.infinity);
                if (_ignore) return;
                _drag.value = 0;
                _closing = 0;
                _armed = null;
              },
              onHorizontalDragUpdate: (e) {
                if (_ignore) return;
                final dx = (_drag.value + e.delta.dx * sign).clamp(
                  -width * .85,
                  width * .85,
                );
                final slot = swipeSlot(dx, width);
                if (widget.haptics && slot != null && _armed != slot)
                  HapticFeedback.selectionClick();
                _armed = slot;
                _drag.value = dx;
              },
              onHorizontalDragCancel: _settle,
              onHorizontalDragEnd: (e) {
                if (_ignore) return;
                final action = widget.actions[_armed];
                final reversed =
                    e.velocity.pixelsPerSecond.dx * sign * _drag.value.sign <
                    -420;
                _settle();
                if (!reversed) action?.onTap();
              },
              child: AnimatedBuilder(
                animation: _drag,
                child: RepaintBoundary(child: widget.child),
                builder: (_, child) {
                  final dx = _drag.value * _closing < 0 ? 0.0 : _drag.value;
                  final slot =
                      swipeSlot(dx, width) ??
                      (dx > 0 ? SwipeSlot.start : SwipeSlot.end);
                  final action = widget.actions[slot]!;
                  final progress = (dx.abs() / (width * .57)).clamp(0.0, 1.0);
                  final tint = Color.lerp(
                    context.appColors.layerAlt,
                    action.tint,
                    .45 + .55 * progress,
                  )!;
                  final foreground = AppColors.foreground(tint);
                  return ClipRect(
                    child: Stack(
                      children: [
                        if (dx != 0)
                          Positioned.fill(
                            child: ExcludeSemantics(
                              child: ColoredBox(
                                color: tint,
                                child: Align(
                                  alignment: dx > 0
                                      ? AlignmentDirectional.centerStart
                                      : AlignmentDirectional.centerEnd,
                                  child: SizedBox(
                                    width: dx.abs(),
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        if (dx.abs() > AppIconSize.md)
                                          Transform.scale(
                                            scale: .82 + progress * .18,
                                            child: AppIcon(
                                              action.icon,
                                              color: foreground,
                                              size: AppIconSize.md,
                                            ),
                                          ),
                                        if (dx.abs() >= AppSpacing.touchTarget)
                                          Flexible(
                                            child: Text(
                                              action.label,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: context
                                                  .appColors
                                                  .typography
                                                  .caption
                                                  .copyWith(color: foreground),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Transform.translate(
                          key: const ValueKey('row'),
                          offset: Offset(dx * sign, 0),
                          child: child,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
