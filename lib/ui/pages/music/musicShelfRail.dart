part of 'musicDetailPages.dart';

/// One lazily built rail for discovery, search results and artist detail.
class MusicShelfRail extends StatelessWidget {
  const MusicShelfRail({super.key, required this.shelf, this.gutter = 0});

  final MusicShelf shelf;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    if (shelf.isEmpty) return const SizedBox.shrink();
    final albums = shelf.albums.isNotEmpty;
    final artists = !albums && shelf.artists.isNotEmpty;
    final count = albums
        ? shelf.albums.length
        : artists
        ? shelf.artists.length
        : shelf.tracks.length;
    final colors = context.appColors;
    final caption = colors.typography.caption;
    final title = caption.copyWith(
      color: colors.text,
      fontWeight: FontWeight.w600,
    );
    final line =
        (MediaQuery.textScalerOf(context).scale(caption.fontSize!) *
                caption.height!)
            .ceilToDouble();
    final width = MediaQuery.sizeOf(context).width;
    final side = artists ? 104.0 : (width * .365).clamp(120.0, 156.0);
    final video = !albums && !artists && shelf.tracks.every((t) => t.isYouTube);
    final artHeight = video ? (side * 9 / 16).clamp(70.0, side) : side;
    final loc = AppLocalizations.of(context);
    return AppRail(
      title: switch (shelf.kind) {
        MusicShelfKind.related => loc.musicMoreFrom(shelf.title),
        MusicShelfKind.soundtrack => 'Anime OST',
        MusicShelfKind.indonesia => '${loc.musicTrend} · Indonesia',
        MusicShelfKind.japan => '${loc.musicTrend} · ${loc.musicJapan}',
        null => shelf.title,
      },
      subtitle: shelf.subtitle,
      gutter: gutter,
      height: artHeight + AppSpacing.sm + 2 * line + AppSpacing.xs,
      itemCount: count,
      itemBuilder: (context, index) {
        if (albums) {
          final album = shelf.albums[index];
          final tag = (shelf, index);
          return _ShelfItem(
            title: album.tracks.isEmpty
                ? album.title
                : album.artist.isEmpty
                ? loc.musicSongCount(album.tracks.length)
                : album.artist,
            subtitle: album.tracks.isEmpty
                ? [
                    if (album.artist.isNotEmpty)
                      album.artist
                    else if (album.subtitle != null)
                      album.subtitle!,
                    if (album.trackCount case final count?)
                      loc.musicSongCount(count),
                  ].join(' · ')
                : null,
            alignStart: album.tracks.isNotEmpty,
            side: side,
            titleStyle: title,
            captionStyle: caption,
            artwork: _MusicArtwork(
              tag: tag,
              child: album.tracks.isNotEmpty
                  ? _MixCover(album: album, size: side)
                  : FluentPoster(
                      url: album.thumbnail,
                      width: side,
                      height: side,
                      radius: AppRadius.md,
                    ),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MusicCollectionPage(
                  browseId: album.id,
                  initialTracks: album.tracks,
                  artworkTag: tag,
                  initialTitle: album.title,
                  initialSubtitle: album.subtitle ?? album.artist,
                  initialCount: album.trackCount,
                  initialThumbnail: album.thumbnail,
                ),
              ),
            ),
          );
        }
        if (artists) {
          final artist = shelf.artists[index];
          final tag = (shelf, index);
          return _ShelfItem(
            title: artist.name,
            side: side,
            titleStyle: title,
            captionStyle: caption,
            artwork: _MusicArtwork(
              tag: tag,
              child: FluentPoster(
                url: artist.thumbnail,
                width: side,
                height: side,
                radius: side / 2,
              ),
            ),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => MusicArtistPage(
                  artistId: artist.id,
                  artworkTag: tag,
                  artistName: artist.name,
                  thumbnail: artist.thumbnail,
                ),
              ),
            ),
          );
        }
        final track = shelf.tracks[index];
        final music = context.read<MusicController>();
        return _ShelfItem(
          title: track.title,
          subtitle: track.playable
              ? musicArtistLabel(loc, track)
              : loc.plUnavailable,
          side: side,
          titleStyle: title,
          captionStyle: caption,
          artwork: video
              ? FluentPoster(
                  url: track.art,
                  width: side,
                  height: artHeight,
                  radius: AppRadius.sm,
                )
              : TrackCover(track, size: side, radius: AppRadius.sm),
          onTap: () => track.playable
              ? music.start(shelf.tracks, index)
              : chooseMusicReplacement(context, music, track),
          onLongPress: () => showTrackContextSheet(context, music, track),
        );
      },
    );
  }
}

class _MixCover extends StatelessWidget {
  const _MixCover({required this.album, required this.size});
  final MusicAlbum album;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(AppRadius.md),
    child: Stack(
      children: [
        PlaylistCollageCover(
          name: album.title,
          tracks: album.tracks,
          size: size,
          radius: 0,
        ),
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                stops: [.4, 1],
                colors: [Colors.transparent, Color(0xd0000000)],
              ),
            ),
          ),
        ),
        Positioned(
          left: 12,
          right: 12,
          bottom: 22,
          child: Text(
            album.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: context.appColors.typography.bodyStrong.copyWith(
              color: Colors.white,
              fontSize: 16,
            ),
          ),
        ),
        Positioned(
          left: 12,
          bottom: 12,
          child: Container(
            width: 28,
            height: 4,
            decoration: BoxDecoration(
              color: context.appColors.accent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ],
    ),
  );
}

class _ShelfItem extends StatelessWidget {
  const _ShelfItem({
    required this.title,
    this.subtitle,
    this.alignStart = false,
    required this.side,
    required this.artwork,
    required this.onTap,
    this.onLongPress,
    required this.titleStyle,
    required this.captionStyle,
  });

  final String title;
  final String? subtitle;
  final bool alignStart;
  final double side;
  final Widget artwork;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final TextStyle titleStyle;
  final TextStyle captionStyle;

  @override
  Widget build(BuildContext context) {
    final artist = subtitle == null && !alignStart;
    return SizedBox(
      width: side,
      child: AppPressable(
        onTap: onTap,
        onLongPress: onLongPress,
        transparentSurface: true,
        child: Column(
          crossAxisAlignment: artist
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: artwork),
            const SizedBox(height: AppSpacing.sm),
            Text(
              title,
              style: titleStyle,
              maxLines: subtitle == null ? 2 : 1,
              textAlign: artist ? TextAlign.center : TextAlign.start,
              overflow: TextOverflow.ellipsis,
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                style: captionStyle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
      ),
    );
  }
}
