part of '../../../ui/pages/music/musicFullPlayer.dart';

class _TopBar extends StatelessWidget {
  const _TopBar(this.track);
  final MusicTrack track;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
      child: Row(
        children: [
          if (track.isNative)
            AppIconButton(
              icon: AppIcons.slidersHorizontal,
              tooltip: loc.audioFxEqualizer,
              onPressed: () => openEqualizerPage(context, android: true),
            ),
          Expanded(
            child: Tooltip(
              message: MaterialLocalizations.of(context).closeButtonTooltip,
              child: InkWell(
                onTap: () => Navigator.of(context).maybePop(),
                child: SizedBox(
                  height: AppSpacing.touchTarget,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.text.withValues(alpha: .44),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.itemTight),
                      Flexible(
                        child: Text(
                          'Nova Music · ${musicSourceLabel(loc, track)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.caption.copyWith(
                            color: colors.text.withValues(alpha: .9),
                            fontWeight: FontWeight.w600,
                            letterSpacing: .35,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (track.isNative)
            AppIconButton(
              icon: AppIcons.headphones,
              tooltip: AudioText.of(context).spatial,
              onPressed: () => openAudioPage(context, const SpatialAudioPage()),
            ),
        ],
      ),
    );
  }
}

class _ListeningPane extends StatelessWidget {
  const _ListeningPane({
    required this.music,
    required this.track,
    required this.onCover,
  });
  final MusicController music;
  final MusicTrack track;
  final VoidCallback onCover;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    context.select((MusicController m) => (m.lyricsOffsetMs, m.failed));
    return LayoutBuilder(
      builder: (context, bounds) {
        // Keep room for the active line and at least three adjacent cues.
        final header = bounds.maxHeight > 360 * scale;
        final controls =
            bounds.maxHeight >= 460 * scale && bounds.maxWidth >= 300;
        final fullControls = bounds.maxHeight >= 570 * scale;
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
                                    musicArtistLabel(
                                      AppLocalizations.of(context),
                                      track,
                                    ),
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
                    const SizedBox(width: 8),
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
                    if (fullControls && !music.failed)
                      MusicSeekBar(key: ValueKey(track), music: music),
                    _Transport(music, compact: !fullControls),
                    if (!music.failed && bounds.maxHeight > 660 * scale)
                      const MusicVolumeBar(),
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
    required this.edge,
    required this.lyrics,
    required this.openQueue,
  });
  final MusicController music;
  final MusicTrack track;
  final bool edge;
  final VoidCallback lyrics;
  final VoidCallback openQueue;

  @override
  Widget build(BuildContext context) {
    final (failed, style, request, error) = context.select(
      (MusicController m) =>
          (m.failed, m.playerStyle, m.playbackRequest, m.playbackError),
    );
    final scale = MediaQuery.textScalerOf(context);
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder<LyricsData?>(
      valueListenable: music.lyricsNotifier,
      builder: (context, cues, _) => LayoutBuilder(
        builder: (context, bounds) {
          final width = bounds.maxWidth;
          final gap = width < 330 ? AppSpacing.md : AppSpacing.xxxl;
          final inset = EdgeInsets.symmetric(horizontal: gap);
          final minimal = style == MusicPlayerStyle.minimal;
          final wide = width >= 600 && width > bounds.maxHeight;
          final compact = bounds.maxHeight < 565 || scale.scale(16) > 23;
          final volume = !failed && !minimal && !compact;
          final preview =
              !compact &&
              !minimal &&
              !failed &&
              cues != null &&
              !cues.isEmpty &&
              !cues.instrumental;
          final maxWidth = math.max(0.0, width - (edge ? 0 : 2 * gap));
          final reserved =
              (compact ? 190 : 212) +
              scale.scale(compact ? 21 : 24) * 1.2 +
              scale.scale(compact ? 15 : 17) * 1.25 +
              (preview ? AppSpacing.touchTarget : 0) +
              (volume ? AppSpacing.touchTarget : 0);
          final available = math.max(140.0, bounds.maxHeight - reserved);
          final ratio = style == MusicPlayerStyle.cassette ? 1.58 : 1.0;
          final artSize = wide
              ? math.min(
                  width * .42,
                  (bounds.maxHeight - 16).clamp(100.0, 440.0) * ratio,
                )
              : edge
              ? width
              : math.min(maxWidth, available * ratio);
          final cover = _PlayerGestures(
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
                          shaderCallback: (rect) => const LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.white, Colors.transparent],
                            stops: [.67, 1],
                          ).createShader(rect),
                          child: _Artwork(music, track, artSize, edge: true),
                        ),
                      )
                    : _Artwork(music, track, artSize),
              ),
            ),
          );
          final controls = Padding(
            padding: inset,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TrackInfo(music, track, openQueue, compact: compact),
                if (preview) _LyricPreview(music, lyrics, cues),
                if (failed) ...[
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      track.isYouTube
                          ? '${loc.musicUnavailable} ${loc.musicAudioSources}'
                          : switch (error) {
                              'permission' => loc.musicAudioPermission,
                              'network' => loc.musicAudioNetwork,
                              'expired' => loc.musicAudioExpired,
                              'unsupported' => loc.musicAudioUnsupported,
                              _ => loc.musicAudioUnavailable,
                            },
                      textAlign: TextAlign.center,
                      style: context.appColors.typography.bodySub,
                    ),
                  ),
                  if (track.isYouTube)
                    TextButton.icon(
                      onPressed: () async {
                        if (!music.failed ||
                            music.loading ||
                            music.playbackRequest != request ||
                            music.current?.id != track.id) {
                          return;
                        }
                        try {
                          await NativeMusicPlayback.openLink(track.id);
                        } on Exception {
                          if (context.mounted) {
                            AppNotification.error(loc.musicLinkError);
                          }
                        }
                      },
                      icon: const Icon(Icons.open_in_new_rounded),
                      label: Text(loc.musicOpenYouTubeMusic),
                    ),
                ] else
                  MusicSeekBar(key: ValueKey(track), music: music),
                if (!compact) const SizedBox(height: 8),
                _Transport(music, compact: compact),
                if (volume) const MusicVolumeBar(),
              ],
            ),
          );
          if (wide) {
            return Row(
              children: [
                Expanded(
                  flex: 9,
                  child: FittedBox(fit: BoxFit.scaleDown, child: cover),
                ),
                Expanded(
                  flex: 11,
                  child: SingleChildScrollView(child: controls),
                ),
              ],
            );
          }
          return SingleChildScrollView(
            physics: const ClampingScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: bounds.maxHeight),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [cover, controls],
              ),
            ),
          );
        },
      ),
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
              onTap: !track.isYouTube
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MusicArtistPage(
                          artistId: track.artistId ?? '',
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
                      musicArtistLabel(loc, track),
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
