import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/ui/models/widgets/player/gestureOverlay.dart';

class NovaGestureLayer extends StatefulWidget {
  const NovaGestureLayer({
    super.key,
    required this.controller,
    required this.child,
    this.enableTouchGestures = true,
  });

  final NovaPlayerController controller;
  final Widget child;
  final bool enableTouchGestures;

  @override
  State<NovaGestureLayer> createState() => _NovaGestureLayerState();
}

class _NovaGestureLayerState extends State<NovaGestureLayer> {
  int _originMs = 0;

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ValueListenableBuilder<bool>(
      valueListenable: ctrl.controlsLocked,
      builder: (context, locked, child) => Stack(fit: StackFit.expand, children: [
        child!,
        GestureOverlay(
          controlsLocked: locked,
          enableHoldToSpeedUp: widget.enableTouchGestures,
          enableDoubleTap: widget.enableTouchGestures,
          enableLevels: widget.enableTouchGestures,
          enableSeek: widget.enableTouchGestures,
          onSingleTap: ctrl.toggleControls,
          onDoubleTapLeft: () => ctrl.seekRelative(-ctrl.skipDurationSeconds),
          onDoubleTapRight: () => ctrl.seekRelative(ctrl.skipDurationSeconds),
          onDoubleTapCenter: ctrl.togglePlayPause,
          onSpeedUpStart: ctrl.startSpeedHold,
          onSpeedUpEnd: ctrl.endSpeedHold,
          onSpeedChange: (increase) => ctrl.adjustSpeedHold(increase ? .25 : -.25),
          getInitialBrightness: () async => ctrl.onBrightnessChanged == null
              ? ctrl.orientationService.readBrightness(ctrl.brightness)
              : ctrl.brightness,
          getInitialVolume: () async => ctrl.snapshot.volume,
          onVolumeUpdate: ctrl.updateVolume,
          onBrightnessUpdate: ctrl.updateBrightness,
          onSeekStart: () {
            if (ctrl.snapshot.duration <= Duration.zero) return;
            _originMs = ctrl.snapshot.position.inMilliseconds;
            ctrl.beginScrub(ctrl.snapshot.position);
          },
          onSeekUpdate: (delta) {
            final duration = ctrl.snapshot.duration.inMilliseconds;
            if (duration <= 0) return;
            final target = _originMs + (delta * duration.clamp(0, 120000)).round();
            ctrl.updateScrub(Duration(milliseconds: target.clamp(0, duration)));
          },
          onSeekEnd: () {
            if (ctrl.timeline.value.isScrubbing) ctrl.endScrub(ctrl.timeline.value.displayPosition);
          },
          onSeekCancel: ctrl.cancelScrub,
        ),
      ]),
      child: widget.child,
    );
  }
}
