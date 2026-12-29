import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/controls/nova_controls_overlay.dart';
import 'package:kumaanime/features/player/gestures/nova_gesture_layer.dart';
import 'package:kumaanime/features/player/overlays/nova_gesture_hud.dart';
import 'package:kumaanime/features/player/overlays/nova_next_episode_overlay.dart';
import 'package:kumaanime/features/player/overlays/nova_skip_pill_overlay.dart';
import 'package:kumaanime/features/player/overlays/nova_status_overlays.dart';
import 'package:kumaanime/features/player/widgets/nova_quality_speed_sheets.dart';

/// Complete modular cinematic viewport for the Nova Video Player.
///
/// Decoupled from any concrete player library: swap [NovaPlayerController.engine]
/// to migrate between Media3/BetterPlayer, FVP, `media_kit`, or test doubles
/// without modifying any UI code.
class NovaPlayerViewport extends StatefulWidget {
  const NovaPlayerViewport({
    super.key,
    required this.controller,
    this.subtitleOverlay,
    this.compact = false,
    this.enableTouchGestures = true,
    this.enableKeyboardShortcuts = true,
    this.extraTopActions = const [],
  });

  final NovaPlayerController controller;
  final Widget? subtitleOverlay;
  final bool compact;
  final bool enableTouchGestures;
  final bool enableKeyboardShortcuts;
  final List<Widget> extraTopActions;

  @override
  State<NovaPlayerViewport> createState() => _NovaPlayerViewportState();
}

class _NovaPlayerViewportState extends State<NovaPlayerViewport>
    with WidgetsBindingObserver {
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.controller.handleLifecycleState(state);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (!widget.enableKeyboardShortcuts || event is KeyUpEvent) {
      return KeyEventResult.ignored;
    }
    final ctrl = widget.controller;
    final key = event.logicalKey;
    if (ctrl.snapshot.isPip) return KeyEventResult.ignored;
    if (key == LogicalKeyboardKey.escape && ctrl.fullscreen.value) {
      ctrl.setFullscreen(false);
      return KeyEventResult.handled;
    }
    if (ctrl.controlsLocked.value) {
      ctrl.showControls();
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      ctrl.togglePlayPause();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.mediaFastForward) {
      ctrl.seekRelative(ctrl.skipDurationSeconds);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.mediaRewind) {
      ctrl.seekRelative(-ctrl.skipDurationSeconds);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      ctrl.updateVolume(ctrl.snapshot.volume + 0.1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      ctrl.updateVolume(ctrl.snapshot.volume - 0.1);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyM) {
      ctrl.updateVolume(ctrl.snapshot.volume > 0.01 ? 0.0 : 1.0);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.keyF || key == LogicalKeyboardKey.f11) {
      ctrl.toggleFullscreen();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  void _openServerFallbackSheet() {
    final ctrl = widget.controller;
    ctrl.setSheetOpen(true);
    NovaPlayerSheetFrame.show<void>(
      context,
      title: 'Switch Server',
      child: NovaServerSheet(
        servers: ctrl.servers,
        onSelected: ctrl.selectServer,
      ),
    ).whenComplete(() => ctrl.setSheetOpen(false));
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.controller;
    return ValueListenableBuilder<bool>(
      valueListenable: ctrl.fullscreen,
      builder: (context, fullscreen, child) => PopScope(
        canPop: !fullscreen,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && fullscreen) ctrl.setFullscreen(false);
        },
        child: child!,
      ),
      child: Focus(
      focusNode: _focusNode,
      autofocus: widget.enableKeyboardShortcuts,
      onKeyEvent: _handleKey,
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Swappable playback engine video surface
            ctrl.engine.buildVideoSurface(context),

            // 2. Subtitle rendering layer (engine-agnostic)
            if (widget.subtitleOverlay != null)
              IgnorePointer(
                child: widget.subtitleOverlay!,
              ),

            ListenableBuilder(
              listenable: ctrl,
              builder: (context, child) => ctrl.snapshot.isPip ? const SizedBox.shrink() : child!,
              child: Listener(
                onPointerDown: (event) => ctrl.pointerDown(event.pointer),
                onPointerUp: (event) => ctrl.pointerUp(event.pointer),
                onPointerCancel: (event) => ctrl.pointerUp(event.pointer),
                onPointerHover: (_) => ctrl.showControls(),
                child: Stack(fit: StackFit.expand, children: [
            NovaGestureLayer(
              controller: ctrl,
              enableTouchGestures: widget.enableTouchGestures,
              child: const SizedBox.expand(),
            ),

            // 4. Animated cinematic controls chrome
            NovaControlsOverlay(
              controller: ctrl,
              compact: widget.compact,
              extraTopActions: widget.extraTopActions,
            ),

            // 5. Floating skip intro/outro pill
            NovaSkipPillOverlay(controller: ctrl),

            // 6. Auto-play next episode countdown card
            NovaNextEpisodeOverlay(controller: ctrl),

            // 7. Brightness / volume / speed-hold / double-tap seek HUDs
            SafeArea(child: NovaGestureHud(controller: ctrl)),

            // 8. Loading, buffering, recovery & error fallback overlays
            NovaStatusOverlays(
              controller: ctrl,
              onSwitchServer:
                  ctrl.servers.isNotEmpty ? _openServerFallbackSheet : null,
            ),
                ]),
              ),
            ),
          ],
        ),
      ),
    ));
  }
}
