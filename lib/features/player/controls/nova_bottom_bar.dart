import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/controls/nova_progress_bar.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';

/// Bottom cinematic controls tray containing [NovaProgressBar] and quick
/// selector pills (episodes, subtitles, quality, speed, aspect fit, fullscreen).
class NovaBottomBar extends StatelessWidget {
  const NovaBottomBar({
    super.key,
    required this.controller,
    required this.onOpenQuality,
    required this.onOpenSpeed,
    required this.onOpenServers,
    required this.onOpenSubtitles,
    required this.onOpenEpisodes,
    this.compact = false,
  });

  final NovaPlayerController controller;
  final VoidCallback onOpenQuality;
  final VoidCallback onOpenSpeed;
  final VoidCallback onOpenServers;
  final VoidCallback onOpenSubtitles;
  final VoidCallback onOpenEpisodes;
  final bool compact;

  String _speedLabel(double speed) {
    if ((speed - 1.0).abs() < 0.01) return '1x';
    return speed == speed.roundToDouble()
        ? '${speed.toStringAsFixed(0)}x'
        : '${speed}x';
  }

  @override
  Widget build(BuildContext context) {
    final snap = controller.snapshot;
    final source = controller.source;

    final fullscreen = ValueListenableBuilder<bool>(
      valueListenable: controller.fullscreen,
      builder: (context, full, _) => NovaGlassButton(
        icon: full ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded,
        tooltip: full ? 'Exit fullscreen' : 'Fullscreen',
        size: 48,
        iconSize: 24,
        onPressed: controller.toggleFullscreen,
      ),
    );
    if (compact) {
      return Row(children: [
        PopupMenuButton<VoidCallback>(
          tooltip: 'Playback options',
          icon: const Icon(Icons.more_horiz_rounded, color: Colors.white),
          onSelected: (open) {
            controller.setSheetOpen(false);
            open();
          },
          onOpened: () => controller.setSheetOpen(true),
          onCanceled: () => controller.setSheetOpen(false),
          itemBuilder: (_) => [
            if (controller.episodes.length > 1)
              PopupMenuItem(value: onOpenEpisodes, child: const Text('Episodes')),
            PopupMenuItem(value: onOpenSubtitles, child: const Text('Subtitles')),
            PopupMenuItem(value: onOpenQuality, child: const Text('Video quality')),
            PopupMenuItem(value: onOpenSpeed, child: const Text('Playback speed')),
            if (controller.servers.isNotEmpty)
              PopupMenuItem(value: onOpenServers, child: const Text('Server')),
            PopupMenuItem(value: controller.cycleFit, child: Text(snap.fit.label)),
          ],
        ),
        Expanded(child: NovaProgressBar(controller: controller)),
        const SizedBox(width: 8),
        fullscreen,
      ]);
    }
    return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: 48, child: NovaProgressBar(controller: controller)),
          Expanded(child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (controller.episodes.length > 1) ...[
                        NovaGlassPill(
                          icon: Icons.playlist_play_rounded,
                          label: 'Episodes',
                          onTap: onOpenEpisodes,
                        ),
                        const SizedBox(width: 8),
                      ],
                      NovaGlassPill(
                        icon: controller.subtitleStyle.enabled
                            ? Icons.subtitles_rounded
                            : Icons.subtitles_off_rounded,
                        label: 'Subtitles',
                        selected: controller.subtitleStyle.enabled,
                        onTap: onOpenSubtitles,
                      ),
                      const SizedBox(width: 8),
                      NovaGlassPill(
                        icon: Icons.high_quality_rounded,
                        label: source.qualityLabel.isEmpty
                            ? 'Auto'
                            : source.qualityLabel,
                        onTap: onOpenQuality,
                      ),
                      const SizedBox(width: 8),
                      NovaGlassPill(
                        icon: Icons.speed_rounded,
                        label: _speedLabel(snap.speed),
                        selected: (snap.speed - 1.0).abs() > 0.01,
                        onTap: onOpenSpeed,
                      ),
                      const SizedBox(width: 8),
                      NovaGlassPill(
                        icon: Icons.aspect_ratio_rounded,
                        label: snap.fit.label,
                        onTap: controller.cycleFit,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              fullscreen,
            ],
          )),
        ],
    );
  }
}
