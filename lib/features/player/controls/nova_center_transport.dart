import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/controllers/nova_player_controller.dart';
import 'package:kumaanime/features/player/widgets/nova_glass_button.dart';

IconData seekIcon(int seconds) => switch (seconds) {
  -30 => Icons.replay_30_rounded,
  -10 => Icons.replay_10_rounded,
  -5 => Icons.replay_5_rounded,
  5 => Icons.forward_5_rounded,
  10 => Icons.forward_10_rounded,
  30 => Icons.forward_30_rounded,
  _ => seconds > 0 ? Icons.forward_rounded : Icons.replay_rounded,
};

/// Centered cinematic transport cluster: prev episode, rewind, play/pause orb,
/// fast-forward, next episode.
class NovaCenterTransport extends StatelessWidget {
  const NovaCenterTransport({
    super.key,
    required this.controller,
    this.compact = false,
    this.width = double.infinity,
  });

  final NovaPlayerController controller;
  final bool compact;
  final double width;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final snap = controller.snapshot;
    final skip = controller.skipDurationSeconds;
    final sideSize = compact ? 48.0 : 50.0;
    final playSize = compact ? 56.0 : 68.0;
    final episodes = controller.episodes.length > 1 && width >= 296;
    final buffering = snap.status == NovaPlaybackStatus.buffering;
    final playing = snap.isPlaying || buffering;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (episodes) ...[
          NovaGlassButton(
            icon: Icons.skip_previous_rounded,
            tooltip: l.nvpPreviousEpisode,
            size: sideSize,
            iconSize: compact ? 22 : 26,
            onPressed: controller.hasPreviousEpisode
                ? controller.playPreviousEpisode
                : null,
          ),
          SizedBox(width: compact ? 10 : 18),
        ],
        if (width >= 180) ...[
          NovaGlassButton(
            icon: seekIcon(-skip),
            tooltip: l.nvpRewind(skip),
            size: sideSize,
            iconSize: compact ? 22 : 26,
            onPressed: () => controller.seekRelative(-skip),
          ),
          SizedBox(width: compact ? 12 : 24),
        ],
        SizedBox.square(
          dimension: playSize,
          child: Stack(
            alignment: Alignment.center,
            children: [
              NovaGlassButton(
                icon: playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                tooltip: playing ? l.ncmPause : l.ncmPlay,
                prominent: true,
                size: playSize,
                iconSize: compact ? 30 : 36,
                onPressed: snap.isInitialized
                    ? controller.togglePlayPause
                    : null,
              ),
              if (buffering)
                Positioned.fill(
                  child: IgnorePointer(
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: AppTokens.onAccent,
                      semanticsLabel: l.nvpBuffering,
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (width >= 180) ...[
          SizedBox(width: compact ? 12 : 24),
          NovaGlassButton(
            icon: seekIcon(skip),
            tooltip: l.nvpForward(skip),
            size: sideSize,
            iconSize: compact ? 22 : 26,
            onPressed: () => controller.seekRelative(skip),
          ),
        ],
        if (episodes) ...[
          SizedBox(width: compact ? 10 : 18),
          NovaGlassButton(
            icon: Icons.skip_next_rounded,
            tooltip: l.nvpNextEpisode,
            size: sideSize,
            iconSize: compact ? 22 : 26,
            onPressed: controller.hasNextEpisode
                ? controller.playNextEpisode
                : null,
          ),
        ],
      ],
    );
  }
}
