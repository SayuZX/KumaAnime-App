part of '../../../ui/pages/music/musicPage.dart';

class _ListeningShelf extends StatelessWidget {
  const _ListeningShelf();

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final (current, duration) = context.select((MusicController m) {
      final track = m.current;
      final resumable =
          track != null &&
          !m.playing &&
          !m.loading &&
          track.playable &&
          !m.failed &&
          m.duration > 0;
      return resumable ? (track, m.duration) : (null, 0);
    });
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (current != null)
          ValueListenableBuilder<int>(
            valueListenable: music.position,
            builder: (context, ms, _) {
              if (ms <= 0 || ms >= duration) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(top: AppSpacing.sm),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(
                        loc.homeContinueListening,
                        style: colors.typography.title,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Material(
                      color: colors.layer,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: music.toggle,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              if (current.isNative)
                                TrackCover(
                                  current,
                                  size: 70,
                                  radius: AppRadius.sm,
                                )
                              else
                                FluentPoster(
                                  url: current.art,
                                  width: 120,
                                  height: 70,
                                  radius: AppRadius.sm,
                                ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      current.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.bodyStrong,
                                    ),
                                    Text(
                                      '${musicTime(ms ~/ 1000)} / ${musicTime(duration ~/ 1000)}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.caption,
                                    ),
                                    const SizedBox(height: 8),
                                    LinearProgressIndicator(
                                      value: (ms / duration).clamp(0.0, 1.0),
                                      minHeight: 3,
                                      borderRadius: BorderRadius.circular(
                                        AppRadius.pill,
                                      ),
                                      color: colors.accent,
                                      backgroundColor: colors.divider,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: AppSpacing.md),
                              NovaIcon(
                                NovaIcons.play,
                                variant: NovaIconVariant.filled,
                                size: 24,
                                color: colors.text,
                                semanticLabel: loc.musicPlay,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        const _RecentlyPlayed(),
      ],
    );
  }
}

class _RecentlyPlayed extends StatelessWidget {
  const _RecentlyPlayed();

  @override
  Widget build(BuildContext context) {
    final (current, _) = context.select(
      (MusicController m) => (m.current, m.tasteRevision),
    );
    final recent = context
        .read<MusicController>()
        .history
        .where(
          (t) =>
              t.playable &&
              (current?.id != t.id || current?.provider != t.provider),
        )
        .take(10)
        .toList(growable: false);
    if (recent.isEmpty) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    return MusicShelfRail(
      shelf: MusicShelf(title: loc.musicRecentPlays, tracks: recent),
    );
  }
}
