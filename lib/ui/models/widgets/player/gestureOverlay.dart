import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// Sits behind the transport and scrubber. The center third leaves vertical
/// drags to the enclosing minimize gesture, even when side controls are on.
class GestureOverlay extends StatefulWidget {
  const GestureOverlay({
    super.key,
    required this.onSingleTap,
    required this.onDoubleTapLeft,
    required this.onDoubleTapCenter,
    required this.onDoubleTapRight,
    required this.onSpeedUpStart,
    required this.onSpeedChange,
    required this.onSpeedUpEnd,
    required this.getInitialVolume,
    required this.getInitialBrightness,
    required this.onVolumeUpdate,
    required this.onBrightnessUpdate,
    required this.onSeekStart,
    required this.onSeekUpdate,
    required this.onSeekEnd,
    required this.onSeekCancel,
    required this.enableHoldToSpeedUp,
    required this.enableLevels,
    required this.enableSeek,
    this.controlsLocked = false,
    this.enableDoubleTap = true,
  });

  final bool controlsLocked;
  final bool enableHoldToSpeedUp;
  final bool enableLevels;
  final bool enableSeek;
  final bool enableDoubleTap;
  final VoidCallback onSingleTap;
  final VoidCallback onDoubleTapLeft;
  final VoidCallback onDoubleTapCenter;
  final VoidCallback onDoubleTapRight;
  final VoidCallback onSpeedUpStart;
  final ValueChanged<bool> onSpeedChange;
  final VoidCallback onSpeedUpEnd;
  final Future<double> Function() getInitialVolume;
  final Future<double> Function() getInitialBrightness;
  final ValueChanged<double> onVolumeUpdate;
  final ValueChanged<double> onBrightnessUpdate;
  final VoidCallback onSeekStart;
  final ValueChanged<double> onSeekUpdate;
  final VoidCallback onSeekEnd;
  final VoidCallback onSeekCancel;

  @override
  State<GestureOverlay> createState() => _GestureOverlayState();
}

class _GestureOverlayState extends State<GestureOverlay> {
  double _doubleTapX = 0;
  double _seekOrigin = 0;
  bool _seeking = false;
  double? _speedOffset;
  int _dragId = 0;
  double? _initialLevel;
  double _delta = 0;
  bool _dragEnded = false;

  void _endHold() {
    if (_speedOffset == null) return;
    _speedOffset = null;
    widget.onSpeedUpEnd();
  }

  void _applyLevel(bool left) {
    if (_initialLevel == null || _delta == 0 || widget.controlsLocked) return;
    final value = (_initialLevel! + _delta).clamp(0.0, 1.0);
    (left ? widget.onBrightnessUpdate : widget.onVolumeUpdate)(value);
  }

  Future<void> _beginLevel(bool left) async {
    final id = ++_dragId;
    _initialLevel = null;
    _delta = 0;
    _dragEnded = false;
    final initial = await (left ? widget.getInitialBrightness : widget.getInitialVolume)();
    if (!mounted || id != _dragId || !widget.enableLevels || !initial.isFinite) return;
    _initialLevel = initial;
    _applyLevel(left);
    if (_dragEnded) _initialLevel = null;
  }

  void _cancelSeek() {
    if (!_seeking) return;
    _seeking = false;
    widget.onSeekCancel();
  }

  Widget _side(bool left, double height) {
    final range = (height * .65).clamp(96.0, 360.0);
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        dragStartBehavior: DragStartBehavior.down,
        onVerticalDragStart: (_) => unawaited(_beginLevel(left)),
        onVerticalDragUpdate: (d) {
          _delta -= d.delta.dy / range;
          _applyLevel(left);
        },
        onVerticalDragEnd: (_) => _dragEnded = true,
        onVerticalDragCancel: () => _dragId++,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hold = widget.enableHoldToSpeedUp && !widget.controlsLocked;
    final seek = widget.enableSeek && !widget.controlsLocked;
    final doubleTap = widget.enableDoubleTap && !widget.controlsLocked;
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth;
      return Listener(
        onPointerCancel: (_) {
          ++_dragId;
          _cancelSeek();
          _endHold();
        },
        child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        dragStartBehavior: DragStartBehavior.down,
        onTap: widget.onSingleTap,
        onDoubleTapDown: !doubleTap ? null : (d) => _doubleTapX = d.localPosition.dx,
        onDoubleTap: !doubleTap ? null : () {
          if (_doubleTapX < width / 3) {
            widget.onDoubleTapLeft();
          } else if (_doubleTapX > width * 2 / 3) {
            widget.onDoubleTapRight();
          } else {
            widget.onDoubleTapCenter();
          }
        },
        onHorizontalDragStart: !seek ? null : (d) {
          _seeking = true;
          _seekOrigin = d.localPosition.dx;
          widget.onSeekStart();
        },
        onHorizontalDragUpdate: !seek ? null : (d) {
          if (width > 0) widget.onSeekUpdate((d.localPosition.dx - _seekOrigin) / width);
        },
        onHorizontalDragEnd: !seek ? null : (_) {
          if (!_seeking) return;
          _seeking = false;
          widget.onSeekEnd();
        },
        onHorizontalDragCancel: !seek ? null : _cancelSeek,
        onLongPressStart: !hold ? null : (_) {
          _speedOffset = 0;
          widget.onSpeedUpStart();
        },
        onLongPressMoveUpdate: !hold ? null : (d) {
          if (_speedOffset == null) return;
          final dx = d.localOffsetFromOrigin.dx;
          if ((dx - _speedOffset!).abs() < 40) return;
          widget.onSpeedChange(dx > _speedOffset!);
          _speedOffset = dx;
        },
        onLongPressEnd: !hold ? null : (_) => _endHold(),
        onLongPressCancel: !hold ? null : _endHold,
        child: widget.controlsLocked || !widget.enableLevels
            ? const SizedBox.expand()
            : SafeArea(
                minimum: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _side(true, box.maxHeight),
                  const Spacer(),
                  _side(false, box.maxHeight),
                ]),
              ),
      ));
    });
  }
}
