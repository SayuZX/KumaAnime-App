part of '../../../ui/pages/music/musicPage.dart';

Future<void> _createPlaylist(
  BuildContext context,
  MusicController music,
) async {
  final name = await showCreatePlaylistDialog(context, music);
  if (!context.mounted || name == null) return;
  music.createPlaylist(name);
  _openPlaylist(context, name);
}

void _openPlaylist(BuildContext context, String name) {
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) =>
          MusicCollectionPage(localPlaylistName: name, initialTitle: name),
    ),
  );
}

List<MapEntry<String, List<MusicTrack>>> _orderedPlaylists(
  MusicController music,
) {
  final favorites = <MapEntry<String, List<MusicTrack>>>[];
  final others = <MapEntry<String, List<MusicTrack>>>[];
  for (final entry in music.playlists.entries) {
    (music.playlistDetails.isFavorite(entry.key) ? favorites : others).add(
      entry,
    );
  }
  return favorites..addAll(others);
}

class _LibraryShelf extends StatelessWidget {
  const _LibraryShelf({required this.onSelect});
  final ValueChanged<MusicSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    context.select(
      (MusicController m) => (m.tasteRevision, m.playlistsRevision),
    );
    final colors = context.appColors;
    final links = [
      (
        MusicSection.favorites,
        loc.msgStickerFavorites,
        NovaIcons.favorite,
        music.favorites.length,
        colors.iris,
      ),
      (
        MusicSection.history,
        loc.dlTabHistory,
        NovaIcons.history,
        music.history.length,
        colors.sky,
      ),
      (
        MusicSection.playlists,
        loc.musicPlaylists,
        NovaIcons.queue,
        music.playlists.length,
        colors.peach,
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  loc.musicLocalLibrary,
                  style: colors.typography.title,
                ),
              ),
            ),
            if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
              AppIconButton(
                icon: Icons.audio_file_outlined,
                tooltip: loc.musicAudioLibrary,
                onPressed: () => onSelect(MusicSection.audio),
              ),
            if (music.playlists.isNotEmpty)
              AppIconButton(
                tooltip: loc.musicNew,
                icon: NovaIcons.add,
                onPressed: () => _createPlaylist(context, music),
              )
            else
              const SizedBox(height: AppSpacing.touchTarget),
          ],
        ),
        LayoutBuilder(
          builder: (context, bounds) {
            final cellWidth = (bounds.maxWidth - 2 * AppSpacing.sm) / 3;
            final stacked =
                cellWidth <
                2 * AppSpacing.md +
                    MediaQuery.textScalerOf(context).scale(13) * 4.9;
            Widget link(int index) {
              final (section, label, icon, count, color) = links[index];
              final glyph = NovaIcon(icon, color: color, size: 22);
              final name = Text(
                label,
                style: colors.typography.bodySub.copyWith(
                  color: colors.text,
                  fontWeight: FontWeight.w600,
                ),
              );
              final number = Text(
                '$count',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: colors.typography.caption,
              );
              return AppPressable(
                onTap: () => onSelect(section),
                color: colors.layer,
                padding: const EdgeInsets.all(AppSpacing.md),
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: stacked
                    ? Row(
                        spacing: AppSpacing.md,
                        children: [
                          glyph,
                          Expanded(child: name),
                          number,
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              glyph,
                              Expanded(
                                child: Align(
                                  alignment: AlignmentDirectional.centerEnd,
                                  child: number,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          name,
                        ],
                      ),
              );
            }

            if (stacked) {
              return Column(
                spacing: AppSpacing.xs,
                children: [for (var i = 0; i < links.length; i++) link(i)],
              );
            }
            return Row(
              spacing: AppSpacing.sm,
              children: [
                for (var i = 0; i < links.length; i++) Expanded(child: link(i)),
              ],
            );
          },
        ),
        if (music.playlists.isEmpty)
          AppPressable(
            transparentSurface: true,
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
            onTap: () => _createPlaylist(context, music),
            child: Row(
              children: [
                Container(
                  width: AppSpacing.touchTarget,
                  height: AppSpacing.touchTarget,
                  decoration: BoxDecoration(
                    color: colors.layer,
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                  ),
                  child: NovaIcon(NovaIcons.add, color: colors.text),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(loc.musicNew, style: colors.typography.bodyStrong),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        loc.musicAddLocalTracks,
                        style: colors.typography.bodySub,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        if (music.playlists.isNotEmpty)
          ListenableBuilder(
            listenable: music.playlistDetails,
            builder: (context, _) => Column(
              children: [
                for (final entry in _orderedPlaylists(music).take(3))
                  _PlaylistRow(name: entry.key, tracks: entry.value),
              ],
            ),
          ),
        if (music.playlists.length > 3)
          TextButton(
            onPressed: () => onSelect(MusicSection.playlists),
            child: Text(loc.homeViewAll),
          ),
      ],
    );
  }
}

class _PlaylistRow extends StatelessWidget {
  const _PlaylistRow({super.key, required this.name, required this.tracks});
  final String name;
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final count = loc.musicSongCount(tracks.length);
    final details = context.read<MusicController>().playlistDetails;
    final cover = details.cover(name);
    final fallback = PlaylistCollageCover(
      name: name,
      tracks: tracks,
      size: 52,
      radius: AppRadius.sm,
    );
    return AppPressable(
      onTap: () => _openPlaylist(context, name),
      transparentSurface: true,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          ExcludeSemantics(
            child: cover == null
                ? fallback
                : ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.sm),
                    child: Image.file(
                      File(cover),
                      width: 52,
                      height: 52,
                      cacheWidth: (52 * MediaQuery.devicePixelRatioOf(context))
                          .ceil(),
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback,
                    ),
                  ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: colors.typography.bodyStrong,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  tracks.isEmpty
                      ? count
                      : '$count · ${musicArtistLabel(loc, tracks.first)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: colors.typography.caption,
                ),
              ],
            ),
          ),
          if (details.isFavorite(name))
            NovaIcon(
              NovaIcons.favorite,
              variant: NovaIconVariant.filled,
              size: 18,
              color: colors.accent,
              semanticLabel: loc.musicFavorite,
            ),
          NovaIcon(NovaIcons.chevronRight, size: 18, color: colors.textSub),
        ],
      ),
    );
  }
}

class _LocalMatches extends StatelessWidget {
  const _LocalMatches({
    required this.query,
    required this.wide,
    required this.filter,
    this.privateOnly = false,
  });
  final bool privateOnly;
  final String query;
  final bool wide;
  final MusicSearchFilter filter;

  @override
  Widget build(BuildContext context) {
    context.select(
      (MusicController m) => (m.tasteRevision, m.playlistsRevision),
    );
    final music = context.read<MusicController>();
    final audio = context.select((MusicController m) => m.audioLibrary);
    final terms = query.toLowerCase().split(RegExp(r'\s+'));
    bool matches(String name) {
      final lower = name.toLowerCase();
      return terms.every(lower.contains);
    }

    final playlists = filter == MusicSearchFilter.songs
        ? const <MapEntry<String, List<MusicTrack>>>[]
        : music.playlists.entries
              .where((e) => matches(e.key))
              .toList(growable: false);
    final seen = <(String, String)>{};
    final songs = <MusicTrack>[];
    if (filter != MusicSearchFilter.playlists) {
      final library = audio
          .followedBy(music.favorites)
          .followedBy(music.history)
          .followedBy(music.playlists.values.expand((list) => list));
      for (final track in library) {
        if ((privateOnly && !track.isNative) ||
            !seen.add((track.provider, track.id)) ||
            !matches('${track.title} ${track.artist}'))
          continue;
        songs.add(track);
      }
    }
    if (playlists.isEmpty && songs.isEmpty) {
      return const SliverToBoxAdapter();
    }
    final loc = AppLocalizations.of(context);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: AppSectionHeading(title: loc.musicLocalLibrary, gutter: 0),
        ),
        if (playlists.isNotEmpty)
          SliverList.builder(
            itemCount: playlists.length,
            itemBuilder: (context, index) {
              final entry = playlists[index];
              return _PlaylistRow(name: entry.key, tracks: entry.value);
            },
          ),
        if (songs.isNotEmpty) _Tracks(songs, wide: wide),
      ],
    );
  }
}

class _FavoriteArtists extends StatelessWidget {
  const _FavoriteArtists();

  @override
  Widget build(BuildContext context) {
    context.select((MusicController m) => m.tasteRevision);
    final favorites = context.read<MusicController>().favorites;
    if (favorites.isEmpty) return const SizedBox.shrink();
    final seen = <(String, String)>{};
    final artists = favorites
        .where((track) => track.isYouTube && !track.madeForKids)
        .where(
          (track) => seen.add((
            track.provider,
            track.artistId ?? track.artist.trim().toLowerCase(),
          )),
        )
        .take(12)
        .toList(growable: false);
    if (artists.isEmpty) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    final caption = context.appColors.typography.bodyStrong;
    const size = 88.0;
    final line =
        MediaQuery.textScalerOf(context).scale(caption.fontSize!) *
        caption.height!;
    return AppRail(
      title: loc.musicPopularArtists,
      gutter: 0,
      height: size + AppSpacing.md + 2 * line.ceilToDouble(),
      itemCount: artists.length,
      itemBuilder: (context, index) {
        final artist = artists[index];
        return AppPressable(
          transparentSurface: true,
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => MusicArtistPage(
                artistId: artist.artistId ?? '',
                artistName: artist.artist,
                thumbnail: artist.art,
              ),
            ),
          ),
          child: SizedBox(
            width: size + AppSpacing.sm,
            child: Column(
              children: [
                TrackCover(artist, size: size, radius: size / 2),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  artist.artist,
                  maxLines: 2,
                  textAlign: TextAlign.center,
                  overflow: TextOverflow.ellipsis,
                  style: caption,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
