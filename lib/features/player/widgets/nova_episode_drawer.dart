import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/animations/animations.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';
import 'package:kumaanime/features/player/models/player_models.dart';

/// Minimalist episode selector sheet with progress bars and active highlight.
class NovaEpisodeSheet extends StatelessWidget {
  const NovaEpisodeSheet({
    super.key,
    required this.episodes,
    required this.onSelect,
  });

  final List<NovaEpisodeItem> episodes;
  final ValueChanged<NovaEpisodeItem> onSelect;

  @override
  Widget build(BuildContext context) {
    if (episodes.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 24),
        child: Center(
          child: Text('Single video item', style: AppTypography.bodySub),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final ep in episodes)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppPressable(
              onTap: () {
                Navigator.of(context).pop();
                onSelect(ep);
              },
              selected: ep.isCurrent,
              pressedScale: 0.985,
              color: AppTokens.layer,
              borderColor: AppTokens.stroke,
              selectedBorderColor: AppTokens.accentBorder,
              borderRadius: BorderRadius.circular(AppRadius.md),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: ep.isCurrent
                              ? AppTokens.accent
                              : AppTokens.layerAlt,
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Text(
                          '${ep.number}',
                          style: AppTypography.bodyStrong.copyWith(
                            fontSize: 13.5,
                            color: ep.isCurrent
                                ? AppTokens.onAccent
                                : AppTokens.text,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              ep.title.isEmpty
                                  ? 'Episode ${ep.number}'
                                  : ep.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.bodyStrong.copyWith(
                                color: ep.isCurrent
                                    ? AppTokens.accent
                                    : AppTokens.text,
                              ),
                            ),
                            if (ep.isCurrent)
                              Text(
                                'Now playing',
                                style: AppTypography.caption.copyWith(
                                  color: AppTokens.accent,
                                ),
                              )
                            else if (ep.isWatched)
                              Text('Watched', style: AppTypography.caption),
                          ],
                        ),
                      ),
                      if (ep.isCurrent)
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 20,
                          color: AppTokens.accent,
                        )
                      else if (ep.isWatched)
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: AppTokens.textSub,
                        ),
                    ],
                  ),
                  if (ep.progress > 0.02 && !ep.isWatched) ...[
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(2),
                      child: LinearProgressIndicator(
                        value: ep.progress.clamp(0.0, 1.0),
                        minHeight: 3,
                        backgroundColor: AppTokens.strokeStrong,
                        color: AppTokens.accent,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
    );
  }
}
