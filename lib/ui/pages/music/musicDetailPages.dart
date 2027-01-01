import 'dart:async';
import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/services/playlist_view.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicAmbient.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';
import 'package:kumaanime/ui/pages/music/musicSheets.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';

part '../../../features/music/widgets/playlist_actions.dart';
part '../../../features/music/widgets/playlist_editor.dart';
part 'musicShelfRail.dart';

class MusicArtistPage extends StatefulWidget {
  const MusicArtistPage({
    super.key,
    required this.artistId,
    required this.artistName,
    this.thumbnail = '',
    this.artworkTag,
  });

  final String artistId;
  final String artistName;
  final String thumbnail;
  final Object? artworkTag;

  @override
  State<MusicArtistPage> createState() => _MusicArtistPageState();
}

class _MusicArtistPageState extends State<MusicArtistPage> {
  late Future<MusicArtist?> _artist = _load();

  Future<MusicArtist?> _load() => context
      .read<MusicController>()
      .repository
      .fetchArtist(widget.artistId, fallbackName: widget.artistName);

  List<MusicTrack> _savedTracks(MusicController music) {
    final artist = widget.artistName.trim().toLowerCase();
    final seen = <String>{};
    return [
      for (final track
          in music.favorites
              .followedBy(music.history)
              .followedBy(music.playlists.values.expand((tracks) => tracks)))
        if (track.isYouTube &&
            (widget.artistId.isNotEmpty && track.artistId != null
                ? track.artistId == widget.artistId
                : track.artist.trim().toLowerCase() == artist) &&
            seen.add(track.id))
          track,
    ];
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    context.select(
      (MusicController m) => (m.tasteRevision, m.playlistsRevision),
    );
    return FutureBuilder<MusicArtist?>(
      future: _artist,
      builder: (context, snapshot) {
        final artist = snapshot.data;
        final songs = artist?.topSongs ?? const <MusicTrack>[];
        final fallback =
            snapshot.connectionState == ConnectionState.done && songs.isEmpty;
        final albums = artist?.albums ?? const <MusicAlbum>[];
        final singles = artist?.singles ?? const <MusicAlbum>[];
        final related = artist?.relatedArtists ?? const <MusicArtist>[];
        return _MusicDetail(
          title: artist?.name ?? widget.artistName,
          subtitle: artist?.subscribers,
          artworkTag: widget.artworkTag,
          thumbnail: artist != null && artist.thumbnail.isNotEmpty
              ? artist.thumbnail
              : widget.thumbnail,
          artist: true,
          savedArtistTracks: fallback,
          tracks: fallback
              ? _savedTracks(context.read<MusicController>())
              : songs,
          loading: snapshot.connectionState != ConnectionState.done,
          error: snapshot.error,
          retry: () => setState(() {
            _artist = _load()..ignore();
          }),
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
    this.initialCount,
    this.artworkTag,
    this.accountBack,
    this.accountActions = const [],
  });

  final String? browseId;
  final String? localPlaylistName;
  final List<MusicTrack> initialTracks;
  final String initialTitle;
  final String? initialSubtitle;
  final String initialThumbnail;
  final int? initialCount;
  final VoidCallback? accountBack;
  final List<Widget> accountActions;
  final Object? artworkTag;

  @override
  State<MusicCollectionPage> createState() => _MusicCollectionPageState();
}

class _MusicCollectionPageState extends State<MusicCollectionPage> {
  String get _title => widget.localPlaylistName ?? widget.initialTitle;
  late Future<MusicAlbum?> _album = _load();

  Future<MusicAlbum?> _load({bool refresh = false}) => context
      .read<MusicController>()
      .repository
      .fetchAlbumOrPlaylist(widget.browseId!, refresh: refresh);

  @override
  Widget build(BuildContext context) {
    if (widget.localPlaylistName != null) {
      return _LocalPlaylist(name: _title, artworkTag: widget.artworkTag);
    }
    if (widget.initialTracks.isNotEmpty || widget.browseId == null) {
      return _MusicDetail(
        title: _title,
        subtitle: widget.initialSubtitle,
        thumbnail: widget.initialThumbnail,
        total: widget.initialCount,
        tracks: widget.initialTracks,
        collage: widget.accountBack == null,
        artworkTag: widget.artworkTag,
        accountBack: widget.accountBack,
        actions: widget.accountActions,
      );
    }
    return FutureBuilder<MusicAlbum?>(
      future: _album,
      builder: (context, snapshot) {
        final album = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        return _MusicDetail(
          title: album != null && album.title.isNotEmpty ? album.title : _title,
          subtitle: album != null && album.artist.isNotEmpty
              ? album.artist
              : album?.subtitle ?? widget.initialSubtitle,
          total: album?.trackCount ?? widget.initialCount,
          actions: [
            if (snapshot.connectionState == ConnectionState.done)
              AppIconButton(
                tooltip: AppLocalizations.of(context).plRefresh,
                icon: AppIcons.refresh,
                onPressed: () =>
                    setState(() => _album = _load(refresh: true)..ignore()),
              ),
          ],
          thumbnail: album != null && album.thumbnail.isNotEmpty
              ? album.thumbnail
              : widget.initialThumbnail,
          artworkTag: widget.artworkTag,
          tracks: album?.tracks ?? const [],
          loading: snapshot.connectionState != ConnectionState.done,
          error: snapshot.error,
          retry: () => setState(() {
            _album = _load(refresh: true)..ignore();
          }),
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
    this.savedArtistTracks = false,
    this.local = false,
    this.editing = false,
    this.total,
    this.accountBack,
    this.controls,
    this.view,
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
  final bool savedArtistTracks;
  final bool local;
  final bool editing;
  final int? total;
  final VoidCallback? accountBack;
  final Widget? controls;
  final PlaylistView? view;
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
        ? 144.0
        : (size.width * .46).clamp(140.0, 196.0);
    final byline = [
      if (subtitle != null && subtitle!.isNotEmpty && subtitle != 'YouTube')
        subtitle!,
      if (tracks.isEmpty || tracks.any((t) => t.isYouTube)) 'YouTube',
    ].join(' · ');
    final shown = view?.tracks ?? tracks;
    final playable = shown.every((track) => track.playable)
        ? shown
        : shown.where((track) => track.playable).toList(growable: false);
    final seconds = tracks.fold<int>(
      0,
      (total, track) => total + track.seconds,
    );
    final hours = seconds ~/ 3600;
    final minutes = seconds ~/ 60 % 60;
    final duration = seconds < 60
        ? musicTime(seconds)
        : [
            if (hours > 0) loc.musicHoursShort(hours),
            if (minutes > 0) loc.musicMinutesShort(minutes),
          ].join(' ');
    final songCount = loc.musicSongCount(total ?? tracks.length);
    final cover = local ? music.playlistDetails.cover(title) : null;
    Widget collageCover() =>
        PlaylistCollageCover(name: title, tracks: tracks, size: side);
    final artwork = accountBack != null
        ? MusicAccountCover(url: thumbnail, size: side)
        : cover != null
        ? ClipRRect(
            borderRadius: BorderRadius.circular(AppRadius.md),
            child: Image.file(
              File(cover),
              width: side,
              height: side,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => collageCover(),
            ),
          )
        : local || collage
        ? collageCover()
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
        onBack: accountBack,
      ),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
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
                              artist ? side / 2 : AppRadius.md,
                            ),
                            boxShadow: AppTokens.shadow(2),
                          ),
                          child: artwork,
                        ),
                      ),
                      const SizedBox(height: AppSpacing.lg),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        style: type.title.copyWith(fontSize: 21),
                        textAlign: TextAlign.center,
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    if (!local && byline.isNotEmpty)
                      Text(
                        byline,
                        style: type.bodySub,
                        textAlign: TextAlign.center,
                      ),
                    if (tracks.isNotEmpty || total != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        '$songCount${seconds > 0 && (total == null || total == tracks.length) && tracks.every((t) => t.seconds > 0) ? ' · $duration' : ''}',
                        style: type.caption,
                        textAlign: TextAlign.center,
                      ),
                      if (!loading && total != null && total! > tracks.length)
                        Text(
                          loc.plPlayableOnly,
                          style: type.caption,
                          textAlign: TextAlign.center,
                        ),
                    ],
                    if (local)
                      TextButton.icon(
                        icon: const Icon(Icons.add_rounded),
                        label: Text(loc.musicAddTracks),
                        onPressed: () => _addSongs(context, music, title),
                      ),
                    if (!editing && playable.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.sm),
                      LayoutBuilder(
                        builder: (context, bounds) {
                          final save = !local && !artist;
                          final stacked =
                              bounds.maxWidth - (save ? 112 : 56) <
                              MediaQuery.textScalerOf(context).scale(14) * 18;
                          final shuffle = FilledButton.tonalIcon(
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(
                                0,
                                AppSpacing.touchTarget,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.sm,
                              ),
                              shape: const StadiumBorder(),
                            ),
                            icon: const NovaIcon(NovaIcons.shuffle),
                            label: Text(
                              loc.musicShuffle,
                              textAlign: TextAlign.center,
                            ),
                            onPressed: () =>
                                music.playCollection(playable, shuffled: true),
                          );
                          return Row(
                            spacing: AppSpacing.sm,
                            children: [
                              if (stacked)
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    spacing: AppSpacing.sm,
                                    children: [
                                      MusicCollectionPlay(playable),
                                      shuffle,
                                    ],
                                  ),
                                )
                              else ...[
                                Expanded(child: MusicCollectionPlay(playable)),
                                Expanded(child: shuffle),
                              ],
                              AppIconButton(
                                backgroundColor: context.appColors.layer,
                                tooltip: loc.plAddAll,
                                icon: Icons.playlist_add_rounded,
                                onPressed: () async {
                                  await music.appendAll(playable);
                                  if (context.mounted)
                                    AppNotification.success(loc.musicEnqueue);
                                },
                              ),
                              if (save)
                                AppIconButton(
                                  backgroundColor: context.appColors.layer,
                                  tooltip: loc.plSaveLocal,
                                  icon: NovaIcons.add,
                                  onPressed: () async {
                                    final name = await showCreatePlaylistDialog(
                                      context,
                                      music,
                                      initialValue: accountBack == null
                                          ? title.characters.take(60).toString()
                                          : '',
                                    );
                                    if (!context.mounted || name == null)
                                      return;
                                    music.createPlaylist(name, shown);
                                    AppNotification.success(
                                      '${loc.musicPlaylists} · $name',
                                    );
                                  },
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                    if (controls != null) controls!,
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
            else if (error != null || (shown.isEmpty && shelves.isEmpty))
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: gutter),
                  child: NovaFeedback(
                    icon: NovaIcons.music,
                    compact: tracks.isNotEmpty,
                    error: error != null,
                    message: error != null
                        ? musicErrorMessage(loc, error)
                        : local
                        ? (tracks.isEmpty
                              ? loc.musicEmptyPlaylist
                              : loc.plNoMatches)
                        : loc.musicEmpty,
                    actionLabel: retry == null ? null : loc.retry,
                    onAction: retry,
                  ),
                ),
              ),
            if (!loading && (shown.isNotEmpty || shelves.isNotEmpty)) ...[
              if (artist && tracks.isNotEmpty)
                SliverToBoxAdapter(
                  child: AppSectionHeading(
                    title: savedArtistTracks
                        ? (loc.musicLocalLibrary)
                        : loc.musicUploads,
                    gutter: gutter,
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                sliver: editing
                    ? _PlaylistEditor(name: title, tracks: tracks)
                    : SliverList.builder(
                        itemCount: shown.length,
                        itemBuilder: (context, i) => MusicTrackRow(
                          shown[i],
                          playlistName: local ? title : null,
                          playlistIndex: local ? view!.originalIndex(i) : null,
                          indexLabel: artist ? null : '${i + 1}',
                          onTap: () => music.start(shown, i),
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

class MusicCollectionPlay extends StatelessWidget {
  const MusicCollectionPlay(this.tracks, {super.key});
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    final (playing, loading, index, _) = context.select(
      (MusicController m) => (m.playing, m.loading, m.index, m.queueRevision),
    );
    final current =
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
        minimumSize: const Size(0, AppSpacing.touchTarget),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        shape: const StadiumBorder(),
      ),
      icon: NovaIcon(
        pause ? NovaIcons.pause : NovaIcons.play,
        variant: NovaIconVariant.filled,
        color: colors.background,
      ),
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
