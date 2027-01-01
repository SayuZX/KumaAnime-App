part of '../../../ui/pages/music/musicFullPlayer.dart';

class _Artwork extends StatelessWidget {
  const _Artwork(this.music, this.track, this.size, {this.edge = false});
  final bool edge;
  final MusicController music;
  final MusicTrack track;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (style, playing, duration) = context.select(
      (MusicController m) => (m.playerStyle, m.playing, m.duration),
    );
    final prefs = music.preferences;
    final reduced = AppAnimations.disabled(context);
    return ListenableBuilder(
      listenable: prefs,
      builder: (context, _) {
        final dimension = edge ? size : size * prefs.artworkScale;
        final frame = MusicArtDesign(
          key: ValueKey((track.id, style)),
          style: style,
          playing:
              playing &&
              (track.isNative ||
                  track.art.isNotEmpty ||
                  style == MusicPlayerStyle.vinyl ||
                  style == MusicPlayerStyle.halo ||
                  style == MusicPlayerStyle.cassette),
          motion: prefs.artworkMotion,
          size: dimension,
          position: music.position,
          duration: duration,
          title: track.title,
          artist: musicArtistLabel(AppLocalizations.of(context), track),
          fullBleed: edge,
          child: TrackCover(track, size: dimension, radius: 0),
        );
        if (reduced) return frame;
        return Hero(
          tag: 'music-cover-${track.id}',
          createRectTween: (begin, end) => RectTween(begin: begin, end: end),
          transitionOnUserGestures: true,
          curve: Curves.linear,
          child: AnimatedScale(
            scale: playing || prefs.artworkMotion == 0 || edge ? 1 : .94,
            duration: AppAnimations.slow,
            curve: AppAnimations.curve,
            child: AnimatedSwitcher(
              duration: prefs.artworkMotion == 0
                  ? Duration.zero
                  : AppAnimations.slow,
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: ScaleTransition(
                  scale: Tween(begin: .91, end: 1.0).animate(animation),
                  child: child,
                ),
              ),
              switchInCurve: AppAnimations.enter,
              switchOutCurve: AppAnimations.curve,
              child: frame,
            ),
          ),
        );
      },
    );
  }
}
