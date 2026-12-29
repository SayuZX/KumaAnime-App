import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/animations/nova_player_animations.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/models/player_state.dart';

/// Minimalist floating HUDs for brightness, volume, speed-hold, and
/// cumulative double-tap seek feedback.
class NovaGestureHud extends StatelessWidget {
  const NovaGestureHud({
    super.key,
    required this.controller,
  });

  final NovaPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final fade = NovaPlayerMotion.hudFade(context);
    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // Brightness / Volume / Speed-hold HUD
          ValueListenableBuilder<NovaGestureHudState>(
            valueListenable: controller.gestureHud,
            builder: (context, hud, _) {
              return AnimatedOpacity(
                duration: fade,
                opacity: hud.visible ? 1.0 : 0.0,
                child: hud.visible
                    ? Align(
                        alignment: hud.kind == NovaGestureHudKind.speed
                            ? const Alignment(0, -0.78)
                            : Alignment.center,
                        child: FittedBox(fit: BoxFit.scaleDown, child: _HudPill(hud: hud)),
                      )
                    : const SizedBox.shrink(),
              );
            },
          ),
          // Double-tap seek feedback (-10s / +20s)
          ValueListenableBuilder<NovaSeekFeedbackState>(
            valueListenable: controller.seekFeedback,
            builder: (context, seek, _) {
              return AnimatedOpacity(
                duration: fade,
                opacity: seek.visible ? 1.0 : 0.0,
                child: seek.visible
                    ? Align(
                        alignment: seek.isForward
                            ? const Alignment(0.62, 0)
                            : const Alignment(-0.62, 0),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xCC12161E),
                            borderRadius: BorderRadius.circular(28),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                seek.isForward
                                    ? Icons.fast_forward_rounded
                                    : Icons.fast_rewind_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                '${seek.isForward ? '+' : '-'}${seek.totalSeconds}s',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : const SizedBox.shrink(),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _HudPill extends StatelessWidget {
  const _HudPill({required this.hud});

  final NovaGestureHudState hud;

  IconData _iconFor() {
    switch (hud.kind) {
      case NovaGestureHudKind.brightness:
        return hud.value < 0.35
            ? Icons.brightness_low_rounded
            : hud.value < 0.7
                ? Icons.brightness_medium_rounded
                : Icons.brightness_high_rounded;
      case NovaGestureHudKind.volume:
        return hud.value <= 0.01
            ? Icons.volume_off_rounded
            : hud.value < 0.5
                ? Icons.volume_down_rounded
                : Icons.volume_up_rounded;
      case NovaGestureHudKind.speed:
        return Icons.fast_forward_rounded;
      case NovaGestureHudKind.none:
        return Icons.circle;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isSpeed = hud.kind == NovaGestureHudKind.speed;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xD910141C),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_iconFor(), size: 18, color: AppTokens.accent),
          const SizedBox(width: 10),
          if (!isSpeed) ...[
            SizedBox(
              width: 96,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: hud.value.clamp(0.0, 1.0),
                  minHeight: 4,
                  backgroundColor: Colors.white.withValues(alpha: 0.22),
                  color: AppTokens.accent,
                ),
              ),
            ),
            const SizedBox(width: 10),
          ],
          Text(
            hud.label,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
