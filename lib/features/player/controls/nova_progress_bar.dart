import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/models/player_state.dart';
import 'package:kumaanime/features/player/animations/nova_player_animations.dart';

/// Isolated, high-frame-rate cinematic progress bar for the Nova Player.
///
/// Subscribes only to [NovaPlayerController.timeline] so 60fps playback ticks
/// and finger scrubbing never rebuild the surrounding controls overlay.
class NovaProgressBar extends StatelessWidget {
  const NovaProgressBar({super.key, required this.controller});

  final NovaPlayerController controller;

  @override
  Widget build(BuildContext context) {
    final accent = AppTokens.accent;
    return ValueListenableBuilder<NovaTimelineState>(
      valueListenable: controller.timeline,
      builder: (context, timeline, _) {
        final totalMs = timeline.duration.inMilliseconds;
        final canScrub = totalMs > 0;
        final progress = timeline.progress;
        final buffered = timeline.bufferedProgress;
        final isScrubbing = timeline.isScrubbing;

        final motion = NovaPlayerMotion.reduced(context) || isScrubbing
            ? Duration.zero
            : const Duration(milliseconds: 120);
        return Row(
          children: [
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatNovaTimecode(timeline.displayPosition),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              flex: 5,
              child: LayoutBuilder(
                builder: (context, box) {
                  final trackWidth = box.maxWidth;

                  Duration positionForDx(double dx) {
                    if (trackWidth <= 0 || totalMs <= 0) return Duration.zero;
                    final fraction = (dx / trackWidth).clamp(0.0, 1.0);
                    return Duration(milliseconds: (fraction * totalMs).round());
                  }

                  String step(int sign) => formatNovaTimecode(
                    Duration(
                      milliseconds:
                          (timeline.displayPosition.inMilliseconds +
                                  sign * controller.skipDurationSeconds * 1000)
                              .clamp(0, totalMs),
                    ),
                  );
                  return Semantics(
                    slider: true,
                    enabled: canScrub,
                    value: formatNovaTimecode(timeline.displayPosition),
                    increasedValue: canScrub ? step(1) : null,
                    decreasedValue: canScrub ? step(-1) : null,
                    onIncrease: canScrub
                        ? () => controller.seekRelative(
                            controller.skipDurationSeconds,
                          )
                        : null,
                    onDecrease: canScrub
                        ? () => controller.seekRelative(
                            -controller.skipDurationSeconds,
                          )
                        : null,
                    child: Listener(
                      onPointerCancel: (_) => controller.cancelScrub(),
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onHorizontalDragStart: canScrub
                            ? (d) => controller.beginScrub(
                                positionForDx(d.localPosition.dx),
                              )
                            : null,
                        onHorizontalDragUpdate: canScrub
                            ? (d) => controller.updateScrub(
                                positionForDx(d.localPosition.dx),
                              )
                            : null,
                        onHorizontalDragEnd: canScrub
                            ? (_) {
                                final current = controller.timeline.value;
                                if (current.isScrubbing)
                                  controller.endScrub(current.displayPosition);
                              }
                            : null,
                        onHorizontalDragCancel: canScrub
                            ? controller.cancelScrub
                            : null,
                        onTapUp: canScrub
                            ? (d) => controller.seekTo(
                                positionForDx(d.localPosition.dx),
                              )
                            : null,
                        child: SizedBox(
                          height: 48,
                          child: Center(
                            child: Stack(
                              clipBehavior: Clip.none,
                              alignment: Alignment.centerLeft,
                              children: [
                                // Track base
                                AnimatedContainer(
                                  duration: motion,
                                  height: isScrubbing ? 5.5 : 3.5,
                                  width: trackWidth,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.22),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                // Buffered range
                                AnimatedContainer(
                                  duration: motion,
                                  height: isScrubbing ? 5.5 : 3.5,
                                  width: trackWidth * buffered,
                                  decoration: BoxDecoration(
                                    color: Colors.white.withValues(alpha: 0.42),
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                                // Active progress with subtle glow
                                AnimatedContainer(
                                  duration: motion,
                                  height: isScrubbing ? 5.5 : 3.5,
                                  width: trackWidth * progress,
                                  decoration: BoxDecoration(
                                    color: accent,
                                    borderRadius: BorderRadius.circular(4),
                                    boxShadow: [
                                      BoxShadow(
                                        color: accent.withValues(alpha: 0.45),
                                        blurRadius: isScrubbing ? 10 : 6,
                                      ),
                                    ],
                                  ),
                                ),
                                // Thumb
                                Positioned(
                                  left:
                                      (trackWidth * progress -
                                              (isScrubbing ? 8 : 6))
                                          .clamp(
                                            0.0,
                                            (trackWidth -
                                                    (isScrubbing ? 16 : 12))
                                                .clamp(0.0, trackWidth),
                                          ),
                                  child: AnimatedContainer(
                                    duration: motion,
                                    width: isScrubbing ? 16 : 12,
                                    height: isScrubbing ? 16 : 12,
                                    decoration: BoxDecoration(
                                      color: Colors.white,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: accent,
                                        width: isScrubbing ? 2.5 : 2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: accent.withValues(alpha: 0.55),
                                          blurRadius: isScrubbing ? 12 : 6,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  formatNovaTimecode(timeline.duration),
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontFeatures: [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
