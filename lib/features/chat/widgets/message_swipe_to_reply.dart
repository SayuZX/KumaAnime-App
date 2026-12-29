import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

class NChatSwipeToReply extends StatefulWidget {
  const NChatSwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
    this.haptics = true,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;
  final bool haptics;

  @override
  State<NChatSwipeToReply> createState() => _NChatSwipeToReplyState();
}

class _NChatSwipeToReplyState extends State<NChatSwipeToReply>
    with SingleTickerProviderStateMixin {
  static const _trigger = NChatTokens.swipeReplyTrigger;
  static const _stretch = NChatTokens.swipeReplyMax - _trigger;
  final _offset = ValueNotifier(0.0);
  AnimationController? _return;
  double _drag = 0;
  bool _rtl = false;
  bool _reduced = false;

  @override
  void didUpdateWidget(covariant NChatSwipeToReply oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) _reset();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    _reduced =
        MediaQuery.disableAnimationsOf(context) || NChatTokens.reduceMotion;
    if (_rtl != rtl || (_reduced && _return?.isAnimating == true)) {
      _reset();
    }
    _rtl = rtl;
  }

  void _reset() {
    _return?.stop();
    _offset.value = 0;
    _drag = 0;
  }

  @override
  void dispose() {
    _return?.dispose();
    _offset.dispose();
    super.dispose();
  }

  void _start(DragStartDetails details) {
    _return?.stop();
    _drag = _offset.value.clamp(0.0, _trigger - 1);
  }

  void _update(DragUpdateDetails details) {
    final delta = _rtl ? -details.delta.dx : details.delta.dx;
    final next = _drag + delta;
    if (widget.haptics && _drag < _trigger && next >= _trigger)
      HapticFeedback.selectionClick();
    _drag = next < 0 ? 0 : next;
    // Keep a 1:1 drag up to the trigger, then asymptotically resist the
    // excess. Reversing the same distance always disarms, even after a fling.
    final extra = _drag - _trigger;
    _offset.value = extra <= 0
        ? _drag
        : _trigger + _stretch * extra / (_stretch + extra);
  }

  void _settle() {
    _drag = 0;
    if (_offset.value == 0 || _return?.isAnimating == true) return;
    if (_reduced) {
      _reset();
      return;
    }
    final controller = _return ??= (AnimationController.unbounded(vsync: this)
      ..addListener(() => _offset.value = _return!.value));
    controller.value = _offset.value;
    controller.animateTo(
      0,
      duration: NovaMotion.settle,
      curve: NovaMotion.spring,
    );
  }

  void _end(DragEndDetails details) {
    final reply = _drag >= _trigger && widget.enabled;
    _settle();
    if (reply) widget.onReply();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final loc = Localizations.of<AppLocalizations>(context, AppLocalizations);
    final palette = context.appColors;
    return Semantics(
      customSemanticsActions: loc == null
          ? null
          : {CustomSemanticsAction(label: loc.ncReply): widget.onReply},
      child: Listener(
        onPointerCancel: (_) => _settle(),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: _start,
          onHorizontalDragUpdate: _update,
          onHorizontalDragEnd: _end,
          onHorizontalDragCancel: _settle,
          child: ValueListenableBuilder<double>(
            valueListenable: _offset,
            child: RepaintBoundary(child: widget.child),
            builder: (context, offset, cachedChild) {
              final progress = (offset / _trigger).clamp(0.0, 1.0);
              final armed = offset >= _trigger;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  if (progress > 0)
                    PositionedDirectional(
                      start: AppSpacing.md,
                      top: 0,
                      bottom: 0,
                      child: Center(
                        child: Transform.scale(
                          scale: _reduced ? 1 : 0.55 + 0.45 * progress,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: armed ? palette.accent : palette.sheet,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              child: Transform.flip(
                                flipX: _rtl,
                                child: AppIcon(
                                  AppIcons.arrowTurnBackward,
                                  size: AppIconSize.md,
                                  color: armed
                                      ? palette.onAccent
                                      : palette.textSub,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  Transform.translate(
                    offset: Offset(_rtl ? -offset : offset, 0),
                    child: cachedChild,
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
