part of '../../../ui/pages/music/musicFullPlayer.dart';

class _TopBar extends StatelessWidget {
  const _TopBar(this.track);
  final MusicTrack track;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: MaterialLocalizations.of(context).closeButtonTooltip,
    child: InkWell(
      onTap: () => Navigator.of(context).maybePop(),
      child: SizedBox(
        height: 48,
        width: double.infinity,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 38,
              height: 4,
              decoration: BoxDecoration(
                color: context.appColors.text.withValues(alpha: .44),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: Text(
                '${AppLocalizations.of(context).musicNow} · ${track.isYouTube ? 'YouTube' : 'Audius'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.appColors.typography.caption.copyWith(
                  color: context.appColors.text.withValues(alpha: .82),
                  fontWeight: FontWeight.w600,
                  letterSpacing: .35,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ListeningPane extends StatelessWidget {
  const _ListeningPane({
    required this.music,
    required this.track,
    required this.showCover,
    required this.onCover,
  });
  final MusicController music;
  final MusicTrack track;
  final bool showCover;
  final VoidCallback onCover;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    context.select((MusicController m) => (m.lyricsOffsetMs, m.failed));
    return LayoutBuilder(
      builder: (context, bounds) {
        final header = showCover && bounds.maxHeight > 320 * scale;
        final controls =
            bounds.maxHeight - (header ? 80 : 0) > 310 * scale &&
            bounds.maxWidth >= 300;
        return Column(
          children: [
            if (header)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 4,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: InkWell(
                        onTap: onCover,
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        child: Row(
                          children: [
                            _Artwork(music, track, 64),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    track.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: colors.typography.bodyStrong,
                                  ),
                                  Text(
                                    track.artist,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: colors.typography.caption,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    _FavoriteButton(
                      key: ValueKey(track),
                      music: music,
                      track: track,
                    ),
                    AppIconButton(
                      icon: Icons.more_horiz_rounded,
                      tooltip: AppLocalizations.of(context).musicTrackMenu,
                      backgroundColor: colors.text.withValues(alpha: .14),
                      onPressed: () =>
                          showTrackContextSheet(context, music, track),
                    ),
                  ],
                ),
              ),
            Expanded(child: _LyricsPane(music, key: ValueKey(track))),
            if (controls)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Column(
                  children: [
                    MusicSeekBar(key: ValueKey(track), music: music),
                    _Transport(music, track),
                    if (bounds.maxHeight > 560 * scale) const MusicVolumeBar(),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

class _PlaybackPane extends StatelessWidget {
  const _PlaybackPane(
    this.music,
    this.track, {
    required this.artwork,
    required this.edge,
    required this.lyrics,
    required this.openQueue,
  });
  final MusicController music;
  final MusicTrack track;
  final bool artwork;
  final bool edge;
  final VoidCallback lyrics;
  final VoidCallback openQueue;

  @override
  Widget build(BuildContext context) {
    final (failed, style) = context.select(
      (MusicController m) => (m.failed, m.playerStyle),
    );
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final scale = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, bounds) {
        final width = bounds.maxWidth;
        final gap = width < 330 ? 12.0 : 24.0;
        final inset = EdgeInsets.symmetric(horizontal: gap);
        final minimal = style == MusicPlayerStyle.minimal;
        final compact =
            track.isYouTube && bounds.maxHeight < (artwork ? 565 : 380);
        final volume =
            !minimal && !compact && bounds.maxHeight > (artwork ? 540 : 320);
        if (compact && artwork && bounds.maxHeight < 350 && width >= 290) {
          final side = math.min(100.0, width * .25);
          return SingleChildScrollView(
            padding: inset,
            child: Column(
              children: [
                Row(
                  children: [
                    _PlayerGestures(
                      music: music,
                      track: track,
                      openQueue: openQueue,
                      child: _Artwork(music, track, side),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _TrackInfo(music, track, openQueue, compact: true),
                    ),
                  ],
                ),
                MusicSeekBar(key: ValueKey(track), music: music, compact: true),
                _Transport(music, track, compact: true),
              ],
            ),
          );
        }
        final maxWidth = style == MusicPlayerStyle.classic && !edge
            ? width * .85
            : math.max(0.0, width - (edge ? 0 : 2 * gap));
        final showLyrics = !compact && !minimal;
        final controls = compact
            ? 164 + scale.scale(21) * 1.2 + scale.scale(15) * 1.25
            : (volume ? 244 : 196) +
                  scale.scale(24) * 1.2 +
                  scale.scale(17) * 1.25 +
                  (showLyrics ? 48 : 0);
        final available = math.max(
          track.isYouTube ? 160.0 : 132.0,
          bounds.maxHeight - controls - 16,
        );
        final artSize = edge
            ? width
            : math.min(
                maxWidth,
                available * (style == MusicPlayerStyle.cassette ? 1.58 : 1),
              );
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: bounds.maxHeight),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                if (artwork)
                  _PlayerGestures(
                    music: music,
                    track: track,
                    openQueue: openQueue,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Center(
                        child: edge
                            ? SizedBox(
                                height: math.min(available, width),
                                child: ShaderMask(
                                  blendMode: BlendMode.dstIn,
                                  shaderCallback: (rect) =>
                                      const LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [
                                          Colors.white,
                                          Colors.transparent,
                                        ],
                                        stops: [.67, 1],
                                      ).createShader(rect),
                                  child: _Artwork(
                                    music,
                                    track,
                                    artSize,
                                    edge: true,
                                  ),
                                ),
                              )
                            : _Artwork(music, track, artSize),
                      ),
                    ),
                  ),
                Padding(
                  padding: inset,
                  child: Column(
                    children: [
                      _TrackInfo(music, track, openQueue, compact: compact),
                      if (failed && track.isAudius)
                        Semantics(
                          liveRegion: true,
                          child: Column(
                            children: [
                              Text(
                                loc.musicUnavailable,
                                textAlign: TextAlign.center,
                                style: colors.typography.bodySub.copyWith(
                                  color: colors.danger,
                                ),
                              ),
                              Wrap(
                                alignment: WrapAlignment.center,
                                children: [
                                  TextButton.icon(
                                    onPressed: music.toggle,
                                    icon: const Icon(Icons.refresh_rounded),
                                    label: Text(loc.retry),
                                  ),
                                  TextButton.icon(
                                    onPressed: () =>
                                        openTrackSource(context, track),
                                    icon: const Icon(Icons.open_in_new_rounded),
                                    label: Text(loc.musicSource),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      if (showLyrics) _LyricPreview(music, lyrics),
                      MusicSeekBar(
                        key: ValueKey(track),
                        music: music,
                        compact: compact,
                      ),
                      if (!compact) const SizedBox(height: 8),
                      _Transport(music, track, compact: compact),
                      if (volume) const MusicVolumeBar(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _TrackInfo extends StatelessWidget {
  const _TrackInfo(
    this.music,
    this.track,
    this.openQueue, {
    required this.compact,
  });
  final bool compact;
  final MusicController music;
  final MusicTrack track;
  final VoidCallback openQueue;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final fill = colors.text.withValues(alpha: .12);
    return Row(
      children: [
        Expanded(
          child: _PlayerGestures(
            music: music,
            track: track,
            openQueue: openQueue,
            child: InkWell(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MusicArtistPage(
                    artistId: track.artistId ?? '',
                    source: track.isYouTube
                        ? MusicSourceType.youtube
                        : MusicSourceType.audius,
                    artistName: track.artist,
                    thumbnail: track.art,
                  ),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: colors.typography.title.copyWith(
                        fontSize: compact ? 21 : 24,
                        height: 1.17,
                        letterSpacing: -.6,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      track.artist,
                      style: colors.typography.subtitle.copyWith(
                        color: colors.text.withValues(alpha: .81),
                        fontSize: compact ? 15 : 17,
                        fontWeight: FontWeight.w400,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (track.explicit) const AppIcon(Icons.explicit_rounded, size: 16),
        const SizedBox(width: 8),
        _FavoriteButton(key: ValueKey(track), music: music, track: track),
        const SizedBox(width: 8),
        AppIconButton(
          icon: Icons.more_horiz_rounded,
          tooltip: loc.musicTrackMenu,
          iconSize: 24,
          backgroundColor: fill,
          onPressed: () => showTrackContextSheet(context, music, track),
        ),
      ],
    );
  }
}
