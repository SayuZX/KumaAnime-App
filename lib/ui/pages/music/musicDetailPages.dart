import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicAmbient.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';
import 'package:kumaanime/ui/pages/music/musicSheets.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:provider/provider.dart';

part 'musicShelfRail.dart';
part '../../../features/music/widgets/playlist_editor.dart';

class MusicArtistPage extends StatefulWidget {
  const MusicArtistPage({
    super.key,
    required this.artistId,
    required this.artistName,
    this.source = MusicSourceType.youtube,
    this.thumbnail = '',
    this.artworkTag,
  });

  final String artistId;
  final String artistName;
  final MusicSourceType source;
  final String thumbnail;
  final Object? artworkTag;

  @override
  State<MusicArtistPage> createState() => _MusicArtistPageState();
}

class _MusicArtistPageState extends State<MusicArtistPage> {
  late Future<MusicArtist?> _artist = _load();

  Future<MusicArtist?> _load() =>
      context.read<MusicController>().repository.fetchArtist(
        widget.artistId,
        fallbackName: widget.artistName,
        source: widget.source,
      );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FutureBuilder<MusicArtist?>(
      future: _artist,
      builder: (context, snapshot) {
        final artist = snapshot.data;
        final songs = artist?.topSongs ?? const <MusicTrack>[];
        final albums = artist?.albums ?? const <MusicAlbum>[];
        final singles = artist?.singles ?? const <MusicAlbum>[];
        final related = artist?.relatedArtists ?? const <MusicArtist>[];
        return _MusicDetail(
          title: artist?.name ?? widget.artistName,
          subtitle: widget.source == MusicSourceType.audius
              ? 'Audius'
              : artist?.subscribers,
          artworkTag: widget.artworkTag,
          thumbnail: artist != null && artist.thumbnail.isNotEmpty
              ? artist.thumbnail
              : widget.thumbnail,
          artist: true,
          tracks: songs,
          loading: snapshot.connectionState != ConnectionState.done,
          error: snapshot.error,
          retry: () => setState(() => _artist = _load()),
          shelves: [
            if (albums.isNotEmpty)
              MusicShelf(title: loc.musicCollections, albums: albums),
            if (singles.isNotEmpty)
              MusicShelf(title: 'Singles & EPs', albums: singles),
            if (related.isNotEmpty)
              MusicShelf(title: loc.musicArtists, artists: related),
          ],
        );
      },
    );
  }
}

class MusicCollectionPage extends StatefulWidget {
  const MusicCollectionPage({
    super.key,
    this.browseId,
    this.localPlaylistName,
    this.initialTracks = const [],
    required this.initialTitle,
    this.initialSubtitle,
    this.initialThumbnail = '',
    this.artworkTag,
  });

  final String? browseId;
  final String? localPlaylistName;
  final List<MusicTrack> initialTracks;
  final String initialTitle;
  final String? initialSubtitle;
  final String initialThumbnail;
  final Object? artworkTag;

  @override
  State<MusicCollectionPage> createState() => _MusicCollectionPageState();
}

class _MusicCollectionPageState extends State<MusicCollectionPage> {
  late String _title = widget.localPlaylistName ?? widget.initialTitle;
  bool _editing = false;
  late Future<MusicAlbum?> _album = _load();

  Future<MusicAlbum?> _load() => context
      .read<MusicController>()
      .repository
      .fetchAlbumOrPlaylist(widget.browseId ?? '');

  @override
  Widget build(BuildContext context) {
    if (widget.localPlaylistName != null) {
      final music = context.read<MusicController>();
      context.select((MusicController m) => m.playlistsRevision);
      final tracks = music.playlists[_title] ?? const <MusicTrack>[];
      final loc = AppLocalizations.of(context);
      return _MusicDetail(
        title: _title,
        local: true,
        tracks: tracks,
        editing: _editing,
        artworkTag: widget.artworkTag,
        actions: [
          if (_editing || tracks.isNotEmpty)
            AppIconButton(
              icon: _editing ? Icons.done_rounded : Icons.edit_note_rounded,
              tooltip: _editing ? loc.sheetDone : loc.msgEdit,
              isSelected: _editing,
              onPressed: () => setState(() => _editing = !_editing),
            ),
          AppIconButton(
            tooltip: loc.musicPlaylistRename,
            icon: AppIcons.edit02,
            onPressed: () async {
              final next = await showCreatePlaylistDialog(
                context,
                music,
                rename: _title,
              );
              if (!context.mounted || next == null) return;
              music.renamePlaylist(_title, next);
              setState(() => _title = next);
            },
          ),
          AppIconButton(
            tooltip: loc.dlDelete,
            icon: AppIcons.delete02,
            color: context.appColors.danger,
            onPressed: () async {
              final confirmed = await AppDialog.confirm(
                context,
                title: loc.musicPlaylistDelete,
                body: _title,
                confirmLabel: loc.dlDelete,
                danger: true,
              );
              if (!context.mounted || !confirmed) return;
              context.read<MusicController>().deletePlaylist(_title);
              Navigator.of(context).pop();
            },
          ),
        ],
      );
    }
    if (widget.initialTracks.isNotEmpty) {
      return _MusicDetail(
        title: _title,
        subtitle: widget.initialSubtitle,
        tracks: widget.initialTracks,
        collage: true,
        artworkTag: widget.artworkTag,
      );
    }
    return FutureBuilder<MusicAlbum?>(
      future: _album,
      builder: (context, snapshot) {
        final album = snapshot.data;
        return _MusicDetail(
          title: album != null && album.title.isNotEmpty ? album.title : _title,
          subtitle: album?.subtitle ?? widget.initialSubtitle ?? album?.artist,
          thumbnail: album != null && album.thumbnail.isNotEmpty
              ? album.thumbnail
              : widget.initialThumbnail,
          artworkTag: widget.artworkTag,
          tracks: album?.tracks ?? const [],
          loading: snapshot.connectionState != ConnectionState.done,
          error: snapshot.error,
          retry: () => setState(() => _album = _load()),
        );
      },
    );
  }
}

class _MusicDetail extends StatelessWidget {
  const _MusicDetail({
    required this.title,
    required this.tracks,
    this.subtitle,
    this.thumbnail = '',
    this.artworkTag,
    this.artist = false,
    this.local = false,
    this.editing = false,
    this.collage = false,
    this.loading = false,
    this.error,
    this.retry,
    this.actions = const [],
    this.shelves = const [],
  });

  final String title;
  final List<MusicTrack> tracks;
  final String? subtitle;
  final String thumbnail;
  final Object? artworkTag;
  final bool artist;
  final bool local;
  final bool editing;
  final bool collage;
  final bool loading;
  final Object? error;
  final VoidCallback? retry;
  final List<Widget> actions;
  final List<MusicShelf> shelves;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    final type = context.appColors.typography;
    final size = MediaQuery.sizeOf(context);
    final gutter = size.width > 800
        ? (size.width - 760) / 2
        : AppSpacing.gutter(size.width);
    final side = size.height < 500
        ? 96.0
        : artist
        ? 156.0
        : (size.width * .55).clamp(156.0, 240.0);
    final byline =
        subtitle ??
        (tracks.firstOrNull?.isAudius == true ? 'Audius' : 'YouTube');
    final seconds = tracks.fold<int>(
      0,
      (total, track) => total + track.seconds,
    );
    final id = loc.localeName.startsWith('id');
    final hours = seconds ~/ 3600;
    final minutes = seconds ~/ 60 % 60;
    final duration = seconds < 60
        ? musicTime(seconds)
        : [
            if (hours > 0) '$hours${id ? 'j' : 'h'}',
            if (minutes > 0) '$minutes${id ? ' mnt' : 'm'}',
          ].join(' ');
    final songCount = id
        ? '${tracks.length} lagu'
        : tracks.length == 1
        ? '1 song'
        : '${tracks.length} songs';
    final artwork = local || collage
        ? PlaylistCollageCover(name: title, tracks: tracks, size: side)
        : FluentPoster(
            url: thumbnail,
            width: side,
            height: side,
            radius: artist ? side / 2 : AppRadius.md,
          );
    return Scaffold(
      appBar: FluentAppBar(
        title: artist
            ? loc.musicArtists
            : local
            ? loc.musicPlaylists
            : loc.musicCollections,
        actions: actions,
      ),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                gutter,
                AppSpacing.sm,
                gutter,
                AppSpacing.lg,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  children: [
                    if (!editing) ...[
                      _MusicArtwork(
                        tag: artworkTag,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(
                              artist ? side / 2 : 20,
                            ),
                            boxShadow: AppTokens.shadow(2),
                          ),
                          child: artwork,
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: type.title.copyWith(
                          fontSize: 24,
                          letterSpacing: -.6,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (!local)
                      Text(
                        byline,
                        style: type.subtitle,
                        textAlign: TextAlign.center,
                      ),
                    if (tracks.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        '$songCount${seconds > 0 && tracks.every((t) => t.seconds > 0) ? ' · $duration' : ''}',
                        style: type.caption,
                        textAlign: TextAlign.center,
                      ),
                    ],
                    if (local)
                      TextButton.icon(
                        icon: const Icon(Icons.add_rounded),
                        label: Text(id ? 'Tambah lagu' : 'Add songs'),
                        onPressed: () => _addSongs(context, music, title),
                      ),
                    if (!editing && tracks.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Expanded(
                            child: FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 56),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                shape: const StadiumBorder(),
                              ),
                              icon: const Icon(Icons.shuffle_rounded),
                              label: Text(
                                loc.musicShuffle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              onPressed: () =>
                                  music.playCollection(tracks, shuffled: true),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: _CollectionPlay(tracks)),
                          if (!local && !artist) ...[
                            const SizedBox(width: 10),
                            AppIconButton(
                              size: 56,
                              backgroundColor: context.appColors.layer,
                              tooltip: loc.accountSave,
                              icon: Icons.add_rounded,
                              onPressed: () async {
                                final name = await showCreatePlaylistDialog(
                                  context,
                                  music,
                                  initialValue: title.characters
                                      .take(60)
                                      .toString(),
                                );
                                if (!context.mounted || name == null) return;
                                music.createPlaylist(name, tracks);
                                AppNotification.success(
                                  '${loc.musicPlaylists} · $name',
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (loading)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                sliver: SliverToBoxAdapter(
                  child: KumaShimmer(
                    enabled: !AppAnimations.disabled(context),
                    child: Column(
                      children: [
                        for (var row = 0; row < 4; row++)
                          const ShimmerBox(
                            height: 56,
                            margin: EdgeInsets.only(bottom: AppSpacing.sm),
                          ),
                      ],
                    ),
                  ),
                ),
              )
            else if (error != null || (tracks.isEmpty && shelves.isEmpty))
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: gutter,
                    vertical: AppSpacing.xxl,
                  ),
                  child: Column(
                    children: [
                      Text(
                        error != null
                            ? musicErrorMessage(loc, error)
                            : local
                            ? (id
                                  ? 'Belum ada lagu dalam playlist ini.'
                                  : 'No songs in this playlist yet.')
                            : loc.musicEmpty,
                        style: type.bodySub,
                        textAlign: TextAlign.center,
                      ),
                      if (retry != null)
                        AppButton.text(label: loc.retry, onPressed: retry),
                    ],
                  ),
                ),
              )
            else ...[
              if (artist && tracks.isNotEmpty)
                SliverToBoxAdapter(
                  child: AppSectionHeading(
                    title: loc.musicUploads,
                    gutter: gutter,
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                sliver: editing
                    ? _PlaylistEditor(name: title, tracks: tracks)
                    : SliverList.builder(
                        itemCount: tracks.length,
                        itemBuilder: (context, i) => MusicTrackRow(
                          tracks[i],
                          playlistName: local ? title : null,
                          playlistIndex: local ? i : null,
                          indexLabel: artist ? null : '${i + 1}',
                          onTap: () => music.start(tracks, i),
                        ),
                      ),
              ),
              for (final shelf in shelves)
                SliverToBoxAdapter(
                  child: MusicShelfRail(shelf: shelf, gutter: gutter),
                ),
            ],
            const SliverToBoxAdapter(child: SizedBox(height: AppSpacing.xxl)),
          ],
        ),
      ),
    );
  }
}

class _CollectionPlay extends StatelessWidget {
  const _CollectionPlay(this.tracks);
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    final (playing, loading, index, _, shuffled) = context.select(
      (MusicController m) =>
          (m.playing, m.loading, m.index, m.queueRevision, m.shuffle),
    );
    final current =
        !shuffled &&
        index >= 0 &&
        index < tracks.length &&
        music.queue.length >= tracks.length &&
        tracks.asMap().entries.every(
          (e) =>
              e.value.id == music.queue[e.key].id &&
              e.value.provider == music.queue[e.key].provider,
        );
    final pause = current && (playing || loading);
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: colors.text,
        foregroundColor: colors.background,
        minimumSize: const Size(0, 56),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        shape: const StadiumBorder(),
      ),
      icon: Icon(pause ? Icons.pause_rounded : Icons.play_arrow_rounded),
      label: Text(
        pause ? loc.dlPause : loc.musicPlayAll,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      onPressed: current ? music.toggle : () => music.playCollection(tracks),
    );
  }
}

class _MusicArtwork extends StatelessWidget {
  const _MusicArtwork({required this.tag, required this.child});
  final Object? tag;
  final Widget child;

  @override
  Widget build(BuildContext context) =>
      tag == null || AppAnimations.disabled(context)
      ? child
      : Hero(tag: tag!, transitionOnUserGestures: true, child: child);
}
