import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/animations/nova_player_animations.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/models/player_state.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';

/// Cinematic corner "Up Next" auto-play countdown card.
class NovaNextEpisodeOverlay extends StatelessWidget {
  const NovaNextEpisodeOverlay({
    super.key,
    required this.controller,
  });

  final NovaPlayerController controller;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<NovaNextEpisodeState>(
      valueListenable: controller.nextEpisode,
      builder: (context, next, _) {
        if (!next.visible) return const SizedBox.shrink();
        return SafeArea(child: LayoutBuilder(builder: (context, box) {
          if (box.maxWidth < 640 || box.maxHeight < 420 || MediaQuery.textScalerOf(context).scale(14) > 18) {
            return Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 60),
                child: Material(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: SizedBox(height: 48, child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Flexible(child: TextButton(
                      onPressed: controller.playNextEpisode,
                      child: Text('UP NEXT IN ${next.remainingSeconds}S', maxLines: 1, overflow: TextOverflow.ellipsis),
                    )),
                    IconButton(tooltip: 'Cancel', onPressed: controller.cancelNextEpisodeCountdown,
                      icon: const Icon(Icons.close_rounded, color: Colors.white)),
                  ])),
                ),
              ),
            );
          }
          return Align(
          alignment: Alignment.bottomRight,
          child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 18, 112),
              child: NovaAnimatedOverlay(
                visible: next.visible,
                slideOffset: const Offset(0, 0.14),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 300),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xEB12161F),
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.16),
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'UP NEXT IN ${next.remainingSeconds}S',
                          style: TextStyle(
                            color: AppTokens.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.0,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          next.nextTitle.isEmpty
                              ? next.episodeLabel
                              : '${next.episodeLabel} · ${next.nextTitle}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(2),
                          child: LinearProgressIndicator(
                            value: next.progress,
                            minHeight: 3,
                            backgroundColor:
                                Colors.white.withValues(alpha: 0.18),
                            color: AppTokens.accent,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            NovaGlassPill(
                              label: 'Cancel',
                              onTap: controller.cancelNextEpisodeCountdown,
                            ),
                            const SizedBox(width: 8),
                            NovaGlassPill(
                              icon: Icons.play_arrow_rounded,
                              label: 'Play now',
                              accentFill: true,
                              onTap: controller.playNextEpisode,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }));
      },
    );
  }
}
