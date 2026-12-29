import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/animations/nova_player_animations.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/controls/nova_bottom_bar.dart';
import 'package:kumaanime/features/player/controls/nova_center_transport.dart';
import 'package:kumaanime/features/player/controls/nova_top_bar.dart';
import 'package:kumaanime/features/player/controls/player_chrome_frame.dart';
import 'package:kumaanime/features/player/widgets/nova_episode_drawer.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';
import 'package:kumaanime/features/player/widgets/nova_quality_speed_sheets.dart';
import 'package:kumaanime/features/player/widgets/nova_subtitle_sheet.dart';

/// Cinematic overlay hosting Nova's top bar, center transport, bottom bar,
/// locked-mode pill, and selector bottom sheets.
class NovaControlsOverlay extends StatelessWidget {
  const NovaControlsOverlay({
    super.key,
    required this.controller,
    this.compact = false,
    this.extraTopActions = const [],
  });

  final NovaPlayerController controller;
  final bool compact;
  final List<Widget> extraTopActions;

  Future<void> _openSheet(
    BuildContext context, {
    required String title,
    String? subtitle,
    required Widget child,
  }) async {
    controller.setSheetOpen(true);
    try {
      await NovaPlayerSheetFrame.show<void>(
        context,
        title: title,
        subtitle: subtitle,
        child: child,
      );
    } finally {
      controller.setSheetOpen(false);
    }
  }

  void _openQuality(BuildContext context) {
    _openSheet(
      context,
      title: 'Video Quality',
      subtitle: controller.source.qualityLabel,
      child: NovaQualitySheet(
        options: controller.qualities,
        onSelected: controller.selectQuality,
      ),
    );
  }

  void _openSpeed(BuildContext context) {
    _openSheet(
      context,
      title: 'Playback Speed',
      child: NovaSpeedSheet(
        speeds: controller.availableSpeeds,
        currentSpeed: controller.snapshot.speed,
        onSelected: controller.setSpeed,
      ),
    );
  }

  void _openServers(BuildContext context) {
    _openSheet(
      context,
      title: 'Streaming Server',
      subtitle: controller.source.serverLabel,
      child: NovaServerSheet(
        servers: controller.servers,
        onSelected: controller.selectServer,
      ),
    );
  }

  void _openSubtitles(BuildContext context) {
    _openSheet(
      context,
      title: 'Subtitles',
      child: NovaSubtitleSheet(
        tracks: controller.subtitles,
        initialStyle: controller.subtitleStyle,
        onSelectTrack: controller.selectSubtitle,
        onStyleChanged: controller.updateSubtitleStyle,
      ),
    );
  }

  void _openEpisodes(BuildContext context) {
    _openSheet(
      context,
      title: 'Episodes',
      subtitle: controller.source.title,
      child: NovaEpisodeSheet(
        episodes: controller.episodes,
        onSelect: controller.selectEpisode,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: controller.controlsVisible,
      builder: (context, visible, _) {
        return ValueListenableBuilder<bool>(
          valueListenable: controller.controlsLocked,
          builder: (context, locked, _) {
            if (locked) {
              return NovaAnimatedOverlay(
                visible: visible,
                child: SafeArea(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 16),
                      child: NovaGlassPill(
                        icon: Icons.lock_open_rounded,
                        label: 'Unlock',
                        accentFill: true,
                        onTap: controller.toggleLock,
                      ),
                    ),
                  ),
                ),
              );
            }

            return NovaAnimatedOverlay(
              visible: visible,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  // Directional obsidian vignettes keep controls legible without
                  // washing out the cinema frame.
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Colors.black.withValues(alpha: 0.72),
                            Colors.black.withValues(alpha: 0.14),
                            Colors.black.withValues(alpha: 0.14),
                            Colors.black.withValues(alpha: 0.82),
                          ],
                          stops: const [0.0, 0.28, 0.68, 1.0],
                        ),
                      ),
                    ),
                  ),
                  ListenableBuilder(
                    listenable: controller,
                    builder: (context, _) => PlayerChromeFrame(
                      compact: compact,
                      top: (layout) => NovaTopBar(
                        controller: controller,
                        compact: layout.compact,
                        extraActions: extraTopActions,
                        onOpenServers: () => _openServers(context),
                      ),
                      center: (layout) => NovaCenterTransport(
                        controller: controller,
                        compact: layout.compact,
                        width: layout.width,
                      ),
                      bottom: (layout) => NovaBottomBar(
                        controller: controller,
                        compact: layout.compact,
                        onOpenQuality: () => _openQuality(context),
                        onOpenSpeed: () => _openSpeed(context),
                        onOpenServers: () => _openServers(context),
                        onOpenSubtitles: () => _openSubtitles(context),
                        onOpenEpisodes: () => _openEpisodes(context),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}
