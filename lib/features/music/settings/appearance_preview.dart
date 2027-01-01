part of 'music_settings.dart';

class _AppearancePreview extends StatelessWidget {
  const _AppearancePreview({
    required this.music,
    required this.preview,
    required this.id,
  });

  final MusicController music;
  final ValueListenable<(_Setting, double)?> preview;
  final bool id;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      music,
      music.preferences,
      preview,
      music.lyricsNotifier,
    ]),
    builder: (context, _) {
      final style = music.playerStyle;
      final prefs = music.preferences;
      final active = preview.value;
      double current(_Setting key, double saved) =>
          active?.$1 == key ? active!.$2 : saved;
      final scale = current(_Setting.artworkScale, prefs.artworkScale);
      final blur = current(_Setting.blur, prefs.blur);
      final track = music.current;
      final hasArtwork =
          track != null && (track.art.isNotEmpty || track.isNative);
      final title = track?.title ?? 'Nova';
      final colors = context.appColors;
      final lyrics = style == MusicPlayerStyle.lyricsFirst;
      final edge = style.supportsFullBleed && prefs.fullBleed;
      final label = _styles[style]!.text(id);
      final height = (MediaQuery.sizeOf(context).height * .23).clamp(
        76.0,
        210.0,
      );
      return ColoredBox(
        color: colors.background,
        child: Semantics(
          label: id ? 'Pratinjau: $label' : 'Preview: $label',
          excludeSemantics: true,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.lg),
            child: SizedBox(
              height: height,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final size =
                      (lyrics ? 64.0 : height * (edge ? 1 : .82)).clamp(
                        0.0,
                        constraints.maxWidth * .48,
                      ) *
                      (edge ? 1 : scale);
                  final background = music.backgroundStyle;
                  final black =
                      background == MusicBackgroundStyle.amoled ||
                      colors.isAmoled;
                  final ink = black ? Colors.white : colors.text;
                  final lines = music.lyricsNotifier.value;
                  final previewLyrics =
                      lyrics &&
                      lines != null &&
                      track?.id == lines.trackId &&
                      !lines.isEmpty &&
                      !lines.instrumental;
                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hasArtwork ||
                          black ||
                          !prefs.dynamicColors ||
                          MediaQuery.highContrastOf(context))
                        MeshAmbientBackground(
                          style: background,
                          artUrl: hasArtwork && prefs.dynamicColors
                              ? track.art
                              : '',
                          fallback:
                              prefs.dynamicColors &&
                                  track != null &&
                                  track.isNative
                              ? musicCoverColors(colors, track)
                              : null,
                          blur: blur,
                          animate: prefs.animatedBackground,
                          playing: true,
                        )
                      else
                        _SampleBackdrop(style: background, blur: blur),
                      Row(
                        children: [
                          SizedBox(width: edge ? 0 : 12),
                          SizedBox(
                            width: edge
                                ? size
                                : (height * .85).clamp(
                                    0.0,
                                    constraints.maxWidth * .48,
                                  ),
                            child: Center(
                              child: MusicArtDesign(
                                style: style,
                                playing: true,
                                motion: prefs.artworkMotion,
                                title: title,
                                artist: track?.artist ?? '',
                                fullBleed: edge,
                                size: size,
                                position: music.position,
                                duration: music.duration,
                                child: hasArtwork
                                    ? TrackCover(track, size: size, radius: 0)
                                    : _SampleCover(size: size),
                              ),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: SizedBox(
                                width: (constraints.maxWidth * .43).clamp(
                                  110.0,
                                  300.0,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.bodySub.copyWith(
                                        color: ink.withValues(alpha: .82),
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    SizedBox(
                                      width: double.infinity,
                                      child: DefaultTextStyle(
                                        maxLines: lyrics ? 3 : 1,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign:
                                            lyrics && prefs.centeredLyrics
                                            ? TextAlign.center
                                            : TextAlign.start,
                                        style: colors.typography.title.copyWith(
                                          color: ink,
                                          fontSize: lyrics
                                              ? 17 *
                                                    current(
                                                      _Setting.lyricsScale,
                                                      prefs.lyricsScale,
                                                    )
                                              : 19,
                                          fontWeight:
                                              lyrics && !prefs.boldLyrics
                                              ? FontWeight.w500
                                              : FontWeight.w700,
                                        ),
                                        child: !previewLyrics
                                            ? Text(title)
                                            : !lines.isSynced
                                            ? Text(lines.plainLyrics.trim())
                                            : ValueListenableBuilder<int>(
                                                valueListenable: music.position,
                                                builder: (_, ms, _) {
                                                  final index = lines
                                                      .activeLineIndex(
                                                        ms,
                                                        offsetMs: music
                                                            .lyricsOffsetMs,
                                                      );
                                                  final line =
                                                      lines.syncedLines[index <
                                                              0
                                                          ? 0
                                                          : index];
                                                  return Text(
                                                    line.text.isEmpty
                                                        ? '•••'
                                                        : line.text,
                                                  );
                                                },
                                              ),
                                      ),
                                    ),
                                    Text(
                                      lyrics
                                          ? (id ? 'Lirik' : 'Lyrics')
                                          : track != null
                                          ? musicArtistLabel(
                                              AppLocalizations.of(context),
                                              track,
                                            )
                                          : (id ? 'Pratinjau' : 'Preview'),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.bodySub.copyWith(
                                        color: ink.withValues(alpha: .82),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                        ],
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      );
    },
  );
}

// The sample remains usable before a track has been chosen.
class _SampleCover extends StatelessWidget {
  const _SampleCover({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      gradient: RadialGradient(
        center: Alignment(-.48, .7),
        radius: 1.5,
        colors: [
          Color(0xffffce83),
          Color(0xffe05877),
          Color(0xff5337aa),
          Color(0xff130e32),
        ],
      ),
    ),
    alignment: Alignment.center,
    child: NovaIcon(NovaIcons.music, color: Colors.white, size: size * .42),
  );
}

class _SampleBackdrop extends StatelessWidget {
  const _SampleBackdrop({required this.style, required this.blur});
  final MusicBackgroundStyle style;
  final double blur;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final mesh = style == MusicBackgroundStyle.mesh;
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: mesh ? Alignment.topLeft : Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.lerp(colors.background, const Color(0xff734de0), .35)!,
                Color.lerp(colors.background, const Color(0xffe05877), .2)!,
              ],
            ),
          ),
        ),
        if (style == MusicBackgroundStyle.blur)
          Opacity(
            opacity: .25,
            child: ImageFiltered(
              enabled: blur > 0,
              imageFilter: ui.ImageFilter.blur(
                sigmaX: blur,
                sigmaY: blur,
                tileMode: ui.TileMode.clamp,
              ),
              child: const FittedBox(
                fit: BoxFit.cover,
                child: _SampleCover(size: 140),
              ),
            ),
          ),
      ],
    );
  }
}
