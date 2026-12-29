part of '../../../ui/pages/music/musicPage.dart';

class _ListeningShelf extends StatelessWidget {
  const _ListeningShelf();

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final (current, duration) = context.select((MusicController m) {
      final track = m.current;
      final resumable = track != null &&
          !m.playing &&
          !m.loading &&
          (track.isYouTube || !m.failed) &&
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
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      loc.homeContinueListening,
                      style: colors.typography.title,
                    ),
                    const SizedBox(height: 10),
                    Material(
                      color: colors.layer,
                      borderRadius: BorderRadius.circular(20),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: music.toggle,
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Row(
                            children: [
                              FluentPoster(
                                url: current.art,
                                width: current.isAudius ? 70 : 120,
                                height: 70,
                                radius: 12,
                              ),
                              const SizedBox(width: 12),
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
                                      style: colors.typography.caption,
                                    ),
                                    const SizedBox(height: 8),
                                    LinearProgressIndicator(
                                      value: (ms / duration).clamp(0.0, 1.0),
                                      minHeight: 3,
                                      color: colors.accent,
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 10),
                              Icon(
                                Icons.play_arrow_rounded,
                                size: 32,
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
    final (current, _, _) = context.select(
      (MusicController m) => (m.current, m.history.firstOrNull, m.history.length),
    );
    final recent = context.read<MusicController>().history
        .where((t) => current?.provider != t.provider || current?.id != t.id)
        .take(10)
        .toList(growable: false);
    if (recent.isEmpty) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    return MusicShelfRail(
      shelf: MusicShelf(
        title: loc.localeName.startsWith('id')
            ? 'Baru diputar'
            : 'Recently played',
        tracks: recent,
      ),
    );
  }
}
