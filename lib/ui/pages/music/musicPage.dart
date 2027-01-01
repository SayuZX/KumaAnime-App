import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/controllers/music_discovery.dart';
import 'package:kumaanime/features/music/services/daily_mixes.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';
import 'package:kumaanime/features/music/services/playlist_view.dart';
import 'package:kumaanime/features/music/widgets/playlist_tools.dart';
import 'package:kumaanime/features/music/settings/music_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicAmbient.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';
import 'package:kumaanime/ui/pages/music/musicSheets.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:provider/provider.dart';

part '../../../features/music/widgets/quick_picks.dart';
part '../../../features/music/widgets/listening_shelf.dart';
part '../../../features/music/widgets/library_shelf.dart';
part '../../../features/music/widgets/audio_library.dart';
part '../../../features/music/widgets/discovery_shelves.dart';
part '../../../features/music/widgets/discovery_preferences.dart';

class MusicPage extends StatefulWidget {
  const MusicPage({super.key});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final MusicDiscoveryController _selection;

  @override
  void initState() {
    super.initState();
    final music = context.read<MusicController>();
    _selection = MusicDiscoveryController(
      music.repository,
      onSearch: (result) {
        if (music.preferences.listenHistory)
          music.taste.searched(result.allTracks);
      },
    );
    _renewSavedMetadata(music);
  }

  Future<void> _renewSavedMetadata(MusicController music) async {
    final items = music.favorites
        .followedBy(music.history)
        .followedBy(music.playlists.values.expand((songs) => songs));
    try {
      final fresh = await music.repository.refreshLibrary(items);
      if (mounted &&
          fresh.isNotEmpty &&
          identical(context.read<MusicController>(), music)) {
        music.refreshLibraryMetadata(fresh);
      }
    } on Exception {
      // A failed refresh must not block access to the local library.
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _selection.dispose();
    _search.dispose();
    super.dispose();
  }

  String _greeting(AppLocalizations loc) {
    final hour = DateTime.now().hour;
    if (hour < 5 || hour >= 22) return loc.musicLateNight;
    if (hour < 12) return loc.homeMorning;
    if (hour < 17) return loc.homeAfternoon;
    return loc.homeEvening;
  }

  void _select(MusicSection shelf, {MusicSearchFilter? filter}) {
    if (shelf != MusicSection.search) {
      _search.clear();
      FocusScope.of(context).unfocus();
    }
    _selection.select(shelf, _search.text, filter: filter);
  }

  void _openLibrary(MusicSection shelf) {
    _select(shelf);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _refresh() async {
    _selection.refresh(_search.text);
    final next = _selection.value;
    final future = next.results ?? next.homeShelves ?? next.richSearch;
    if (future == null) return;
    try {
      await future;
    } on Exception {
      // FutureBuilder presents the provider error and owns retry.
    }
  }

  void _applySuggestion(String suggestion) {
    _search.value = TextEditingValue(
      text: suggestion,
      selection: TextSelection.collapsed(offset: suggestion.length),
    );
    FocusScope.of(context).unfocus();
    _select(MusicSection.search);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1120),
          child: LayoutBuilder(
            builder: (context, bounds) {
              final gutter = AppSpacing.gutter(bounds.maxWidth);
              final width = bounds.maxWidth - 2 * gutter;
              final wide = width >= 680;
              final inline =
                  wide && MediaQuery.textScalerOf(context).scale(14) <= 20;
              final search = ValueListenableBuilder<MusicSelection>(
                valueListenable: _selection,
                builder: (context, selection, _) {
                  final local = selection.shelf == MusicSection.audio;
                  final narrow =
                      width <
                      MediaQuery.textScalerOf(context).scale(14) * 13 +
                          AppSpacing.touchTarget +
                          AppSpacing.md;
                  return AppSearchField(
                    compact: true,
                    hint: local
                        ? loc.musicAudioSearch
                        : narrow
                        ? loc.searchTitle
                        : loc.musicFindContent,
                    controller: _search,
                    margin: EdgeInsets.zero,
                    debounce: Duration.zero,
                    onChanged: local ? null : _selection.edit,
                    onSubmitted: local
                        ? (_) => FocusScope.of(context).unfocus()
                        : (value) =>
                              _selection.select(MusicSection.search, value),
                  );
                },
              );
              final scroll = CustomScrollView(
                controller: _scroll,
                physics: const AlwaysScrollableScrollPhysics(),
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(
                      gutter,
                      AppSpacing.sm,
                      gutter,
                      0,
                    ),
                    sliver: SliverMainAxisGroup(
                      slivers: [
                        SliverToBoxAdapter(
                          child: Row(
                            children: [
                              Expanded(
                                child: Semantics(
                                  header: true,
                                  child: Text(
                                    _greeting(loc),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.appColors.typography.title
                                        .copyWith(
                                          fontSize: width < 340 ? 19 : 21,
                                        ),
                                  ),
                                ),
                              ),
                              if (inline) Expanded(flex: 2, child: search),
                              if (inline) const SizedBox(width: AppSpacing.sm),
                              ValueListenableBuilder<MusicSelection>(
                                valueListenable: _selection,
                                builder: (_, selection, _) => Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (selection.shelf !=
                                            MusicSection.trending &&
                                        (selection.results != null ||
                                            selection.homeShelves != null ||
                                            selection.richSearch != null))
                                      AppIconButton(
                                        tooltip: loc.cbRefresh,
                                        icon: AppIcons.refresh,
                                        onPressed: _refresh,
                                      ),
                                    AppIconButton(
                                      tooltip: loc.discoveryPreferences,
                                      icon: Icons.tune_rounded,
                                      onPressed: () =>
                                          _openDiscoveryPreferences(context),
                                    ),
                                  ],
                                ),
                              ),
                              AppIconButton(
                                tooltip: loc.musicPreferencesTitle,
                                icon: NovaIcons.settings,
                                onPressed: () => openMusicSettings(
                                  context,
                                  context.read<MusicController>(),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!inline)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(
                                top: AppSpacing.xs,
                              ),
                              child: search,
                            ),
                          ),
                        ValueListenableBuilder<List<String>>(
                          valueListenable: _selection.suggestions,
                          builder: (context, items, _) {
                            if (items.isEmpty) {
                              return const SliverToBoxAdapter(
                                child: SizedBox.shrink(),
                              );
                            }
                            return SliverToBoxAdapter(
                              child: Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.sm,
                                ),
                                child: SizedBox(
                                  height: math.max(
                                    AppSpacing.touchTarget,
                                    MediaQuery.textScalerOf(context).scale(12) *
                                            1.4 +
                                        AppSpacing.xxxl,
                                  ),
                                  child: ListView.separated(
                                    scrollDirection: Axis.horizontal,
                                    itemCount: items.length,
                                    separatorBuilder: (_, _) =>
                                        const SizedBox(width: AppSpacing.xs),
                                    itemBuilder: (context, i) => ActionChip(
                                      label: ConstrainedBox(
                                        constraints: BoxConstraints(
                                          maxWidth: width * .72,
                                        ),
                                        child: Text(
                                          items[i],
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: context
                                              .appColors
                                              .typography
                                              .caption,
                                        ),
                                      ),
                                      onPressed: () =>
                                          _applySuggestion(items[i]),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        const _StorageWarning(),
                        ValueListenableBuilder<MusicSelection>(
                          valueListenable: _selection,
                          builder: (context, selection, _) {
                            return SliverMainAxisGroup(
                              slivers: [
                                SliverToBoxAdapter(
                                  child: _ShelfPicker(
                                    selected: selection.shelf,
                                    onSelect: _select,
                                  ),
                                ),
                                if (selection.shelf == MusicSection.trending)
                                  const SliverToBoxAdapter(
                                    child: _ListeningShelf(),
                                  ),
                                if (selection.richSearch != null)
                                  _RichSearchSliver(
                                    future: selection.richSearch!,
                                    loadMore: _selection.loadMore,
                                    loadingMore: selection.loadingMore,
                                    pageError: selection.pageError,
                                    query: selection.query!,
                                    filter: selection.filter,
                                    wide: wide,
                                    onFilterChanged: (f) =>
                                        _select(MusicSection.search, filter: f),
                                    onRetry: _refresh,
                                  )
                                else if (selection.shelf ==
                                        MusicSection.explore &&
                                    selection.homeShelves != null)
                                  ListenableBuilder(
                                    listenable: context
                                        .read<MusicController>()
                                        .taste,
                                    builder: (context, _) => _HomeShelvesSliver(
                                      future: selection.homeShelves!,
                                      onRetry: _refresh,
                                    ),
                                  )
                                else if (selection.results != null)
                                  _Discovery(
                                    key: ValueKey(selection.shelf),
                                    results: selection.results!,
                                    home:
                                        selection.shelf ==
                                        MusicSection.trending,
                                    wide: wide,
                                    onRetry: _refresh,
                                    onSelect: _openLibrary,
                                  )
                                else if (selection.shelf == MusicSection.audio)
                                  _AudioLibrary(search: _search, wide: wide)
                                else
                                  _Library(
                                    shelf: selection.shelf,
                                    wide: wide,
                                    discovery: _selection,
                                  ),
                              ],
                            );
                          },
                        ),
                        const _DockClearance(),
                      ],
                    ),
                  ),
                ],
              );
              return ValueListenableBuilder<MusicSelection>(
                valueListenable: _selection,
                child: scroll,
                builder: (context, selection, child) {
                  final remote =
                      selection.results != null ||
                      selection.homeShelves != null ||
                      selection.richSearch != null;
                  return RefreshIndicator(
                    onRefresh: _refresh,
                    notificationPredicate: (event) =>
                        remote && event.depth == 0,
                    child: child!,
                  );
                },
              );
            },
          ),
        ),
      ),
    );
  }
}

class _ShelfPicker extends StatelessWidget {
  const _ShelfPicker({required this.selected, required this.onSelect});

  final MusicSection selected;
  final ValueChanged<MusicSection> onSelect;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return NovaTabBar<MusicSection>(
      margin: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
      selected: selected,
      values: [
        if (selected == MusicSection.search) MusicSection.search,
        MusicSection.trending,
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android)
          MusicSection.audio,
        MusicSection.explore,
        MusicSection.playlists,
        MusicSection.favorites,
        MusicSection.history,
        MusicSection.soundtrack,
        MusicSection.opening,
        MusicSection.ending,
      ],
      labelOf: (section) => switch (section) {
        MusicSection.trending => loc.cbRecommended,
        MusicSection.audio => loc.musicAudioLibrary,
        MusicSection.explore => loc.musicExplore,
        MusicSection.playlists => loc.musicPlaylists,
        MusicSection.favorites => loc.msgStickerFavorites,
        MusicSection.history => loc.dlTabHistory,
        MusicSection.soundtrack => 'Anime OST',
        MusicSection.opening => 'Opening',
        MusicSection.ending => 'Ending',
        MusicSection.search => loc.navSearch,
      },
      onChanged: onSelect,
    );
  }
}

class _ChannelPlaylists extends StatefulWidget {
  const _ChannelPlaylists({super.key, required this.tracks});
  final List<MusicTrack> tracks;

  @override
  State<_ChannelPlaylists> createState() => _ChannelPlaylistsState();
}

class _ChannelPlaylistsState extends State<_ChannelPlaylists> {
  late Future<List<MusicAlbum>> _collections = _load();

  Future<List<MusicAlbum>> _load() => context
      .read<MusicController>()
      .repository
      .featuredCollections(widget.tracks);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FutureBuilder<List<MusicAlbum>>(
      future: _collections,
      builder: (context, snapshot) {
        final albums = snapshot.data
            ?.where(
              (item) => MusicTrendingService.allowedCollection(
                item.title,
                item.artist,
                hidden: context.read<MusicController>().taste.isHidden,
              ),
            )
            .toList(growable: false);
        if (snapshot.hasError) {
          return _ShelfError(
            title: loc.musicCollections,
            error: snapshot.error!,
            onRetry: () => setState(() {
              _collections = _load()..ignore();
            }),
          );
        }
        if (albums == null || albums.isEmpty) return const SizedBox.shrink();
        final playlists = albums.every((album) => album.isPlaylist);
        return MusicShelfRail(
          shelf: MusicShelf(
            title: !playlists
                ? loc.musicCollections
                : loc.musicFeaturedCollections,
            subtitle: 'YouTube',
            albums: albums,
          ),
        );
      },
    );
  }
}

class _ShelfError extends StatelessWidget {
  const _ShelfError({
    required this.title,
    required this.error,
    required this.onRetry,
  });
  final String title;
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final failure = error;
    if (failure is YouTubeApiException &&
        failure.kind == YouTubeApiErrorKind.notFound) {
      return const SizedBox.shrink();
    }
    return NovaFeedback(
      title: title,
      message: musicErrorMessage(loc, failure),
      compact: true,
      error: true,
      icon: NovaIcons.music,
      actionIcon: AppIcons.refresh,
      actionLabel: loc.retry,
      onAction: onRetry,
    );
  }
}

class _HomeShelvesSliver extends StatelessWidget {
  const _HomeShelvesSliver({
    required this.future,
    required this.onRetry,
    this.profile,
  });

  final Future<List<MusicShelf>> future;
  final VoidCallback onRetry;
  final MusicAffinity? profile;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MusicShelf>>(
      future: future,
      builder: (context, snap) {
        final recommendations = profile;
        if (snap.connectionState != ConnectionState.done) {
          if (recommendations != null)
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          return const SliverToBoxAdapter(child: _LoadingTracks());
        }
        final taste = context.read<MusicController>().taste;
        final shelves = <MusicShelf>[];
        for (final shelf in snap.data ?? const <MusicShelf>[]) {
          final tracks = shelf.tracks
              .where(taste.includes)
              .toList(growable: false);
          if (tracks.isEmpty) continue;
          shelves.add(
            MusicShelf(
              title: shelf.title,
              kind: shelf.kind,
              tracks: tracks,
              subtitle: 'YouTube',
            ),
          );
        }
        final loc = AppLocalizations.of(context);
        final title = loc.musicRecommendedTracks;
        if (shelves.isEmpty) {
          if (recommendations != null) {
            return SliverToBoxAdapter(
              child: snap.hasError
                  ? _ShelfError(
                      title: title,
                      error: snap.error!,
                      onRetry: onRetry,
                    )
                  : null,
            );
          }
          return _Message(
            icon: NovaIcons.music,
            error: snap.hasError,
            text: snap.hasError
                ? musicErrorMessage(loc, snap.error)
                : loc.musicEmpty,
            onRetry: onRetry,
          );
        }

        if (recommendations != null) {
          return SliverToBoxAdapter(
            child: MusicShelfRail(
              shelf: MusicShelf(
                title: title,
                subtitle:
                    '${shelves.map((s) => s.title).join(' · ')} · YouTube',
                tracks: recommendations.recommend([
                  for (final shelf in shelves) ...shelf.tracks,
                ]),
              ),
            ),
          );
        }
        return SliverList.builder(
          itemCount: shelves.length,
          itemBuilder: (context, index) =>
              MusicShelfRail(shelf: shelves[index]),
        );
      },
    );
  }
}

class _RichSearchSliver extends StatelessWidget {
  const _RichSearchSliver({
    required this.future,
    required this.loadMore,
    required this.loadingMore,
    required this.pageError,
    required this.query,
    required this.filter,
    required this.wide,
    required this.onFilterChanged,
    required this.onRetry,
  });

  final Future<MusicSearchResult> future;
  final VoidCallback loadMore;
  final bool loadingMore;
  final Object? pageError;
  final String query;
  final MusicSearchFilter filter;
  final bool wide;
  final ValueChanged<MusicSearchFilter> onFilterChanged;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: FluentSegmented<MusicSearchFilter>(
            margin: const EdgeInsets.only(bottom: AppSpacing.sm),
            values: MusicSearchFilter.values,
            selected: filter,
            labelOf: (f) => switch (f) {
              MusicSearchFilter.all => loc.musicFilterAll,
              MusicSearchFilter.songs => loc.musicSongs,
              MusicSearchFilter.videos => loc.musicVideos,
              MusicSearchFilter.albums => loc.musicAlbums,
              MusicSearchFilter.artists => loc.musicArtists,
              MusicSearchFilter.playlists => loc.musicPlaylists,
            },
            onChanged: onFilterChanged,
          ),
        ),
        FutureBuilder<MusicSearchResult>(
          future: future,
          builder: (context, snap) {
            final local =
                filter == MusicSearchFilter.all ||
                filter == MusicSearchFilter.songs ||
                filter == MusicSearchFilter.playlists;
            if (snap.connectionState != ConnectionState.done) {
              return SliverMainAxisGroup(
                slivers: [
                  const SliverToBoxAdapter(child: _LoadingTracks()),
                  if (local)
                    _LocalMatches(query: query, wide: wide, filter: filter),
                ],
              );
            }
            final res = snap.data;
            if (res == null ||
                (res.isEmpty && (res.nextPageToken?.isEmpty ?? true))) {
              return SliverMainAxisGroup(
                slivers: [
                  _Message(
                    icon: snap.hasError ? NovaIcons.music : AppIcons.search01,
                    error: snap.hasError,
                    text: snap.hasError
                        ? musicErrorMessage(loc, snap.error)
                        : loc.musicEmpty,
                    onRetry: snap.hasError ? onRetry : null,
                  ),
                  if (local)
                    _LocalMatches(query: query, wide: wide, filter: filter),
                ],
              );
            }

            final tracks = filter == MusicSearchFilter.videos
                ? res.videos
                : (filter == MusicSearchFilter.songs
                      ? res.songs
                      : res.allTracks);

            return SliverMainAxisGroup(
              slivers: [
                if (local)
                  _LocalMatches(
                    query: query,
                    wide: wide,
                    filter: filter,
                    privateOnly: true,
                  ),
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Text('YouTube'),
                  ),
                ),
                if (res.artists.isNotEmpty)
                  SliverToBoxAdapter(
                    child: MusicShelfRail(
                      shelf: MusicShelf(
                        title: loc.musicArtists,
                        artists: res.artists,
                      ),
                    ),
                  ),
                if (res.albums.isNotEmpty)
                  SliverToBoxAdapter(
                    child: MusicShelfRail(
                      shelf: MusicShelf(
                        title: loc.musicAlbums,
                        albums: res.albums,
                      ),
                    ),
                  ),
                if (res.playlists.isNotEmpty)
                  SliverToBoxAdapter(
                    child: MusicShelfRail(
                      shelf: MusicShelf(
                        title: loc.musicPlaylists,
                        albums: res.playlists,
                      ),
                    ),
                  ),
                if (tracks.isNotEmpty) _Tracks(tracks, wide: wide),
                if (loadingMore)
                  const SliverToBoxAdapter(child: LinearProgressIndicator())
                else if (pageError != null)
                  _Message(
                    icon: NovaIcons.music,
                    text: musicErrorMessage(loc, pageError),
                    onRetry: loadMore,
                    error: true,
                  )
                else if (res.nextPageToken?.isNotEmpty == true)
                  SliverToBoxAdapter(
                    child: Center(
                      child: TextButton(
                        onPressed: loadMore,
                        child: Text(loc.loadMore),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _Spotlight extends StatelessWidget {
  const _Spotlight({required this.track, required this.onPlay});

  final MusicTrack track;
  final VoidCallback onPlay;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final active = context.select<MusicController, bool>(
      (m) => m.current?.id == track.id && m.current?.provider == track.provider,
    );
    return LayoutBuilder(
      builder: (context, bounds) {
        final colors = context.appColors;
        final wide = bounds.maxWidth >= 540;
        final art = FluentPoster(
          url: track.art,
          width: wide ? 216 : 120,
          height: wide ? 122 : 70,
          radius: AppRadius.sm,
        );
        final info = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              track.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: wide
                  ? colors.typography.title
                  : colors.typography.subtitle,
            ),
            const SizedBox(height: AppSpacing.xs),
            Text(
              track.seconds > 0
                  ? '${track.artist} · ${musicTime(track.seconds)}'
                  : track.artist,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: colors.typography.bodySub,
            ),
          ],
        );
        final actions = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIconButton(
              tooltip: loc.musicPlay,
              icon: AppIcons.play,
              filled: true,
              onPressed: onPlay,
            ),
            TrackFavorite(track),
            TrackMenu(track),
          ],
        );
        final tight =
            bounds.maxWidth < 320 ||
            MediaQuery.textScalerOf(context).scale(14) > 21;
        return AppAnimatedCard(
          radius: AppRadius.lg,
          border: false,
          selected: active,
          onTap: onPlay,
          semanticsLabel: '${loc.musicPlay} · ${track.title}',
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Row(
                  children: [
                    art,
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: tight || wide
                          ? info
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                info,
                                const SizedBox(height: AppSpacing.sm),
                                actions,
                              ],
                            ),
                    ),
                    if (!tight && wide) actions,
                  ],
                ),
                if (tight) ...[const SizedBox(height: AppSpacing.sm), actions],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Library extends StatelessWidget {
  const _Library({
    required this.shelf,
    required this.wide,
    required this.discovery,
  });
  final MusicDiscoveryController discovery;

  final MusicSection shelf;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    if (shelf == MusicSection.playlists) {
      context.select((MusicController m) => m.playlistsRevision);
      return ListenableBuilder(
        listenable: music.playlistDetails,
        builder: (context, _) {
          final entries = _orderedPlaylists(music);
          return SliverMainAxisGroup(
            slivers: [
              const SliverToBoxAdapter(child: MusicPlaylistTools()),
              SliverToBoxAdapter(
                child: ListenableBuilder(
                  listenable: discovery.chart,
                  builder: (_, _) =>
                      _SmartPlaylists(trending: discovery.indonesia),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton.icon(
                      onPressed: () => _createPlaylist(context, music),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(loc.musicNew),
                    ),
                  ),
                ),
              ),
              if (entries.isEmpty)
                _Message(icon: AppIcons.listView, text: loc.musicPlaylistEmpty)
              else
                SliverList.builder(
                  itemCount: entries.length,
                  itemBuilder: (context, i) {
                    final entry = entries[i];
                    return _PlaylistRow(
                      key: ValueKey(entry.key),
                      name: entry.key,
                      tracks: entry.value,
                    );
                  },
                ),
            ],
          );
        },
      );
    }

    final favorites = shelf == MusicSection.favorites;
    context.select((MusicController m) => m.tasteRevision);
    final tracks = favorites ? music.favorites : music.history;
    if (tracks.isEmpty) {
      return _Message(
        icon: favorites ? AppIcons.favourite : AppIcons.clock01,
        text: loc.musicLibraryEmpty,
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        if (!favorites)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.xs),
              child: Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => _clearMusicHistory(context, music),
                  child: Text(loc.musicClearHistory),
                ),
              ),
            ),
          ),
        _Tracks(tracks, wide: wide),
      ],
    );
  }
}

class _Tracks extends StatelessWidget {
  const _Tracks(this.tracks, {required this.wide, this.start = 0});

  final List<MusicTrack> tracks;
  final bool wide;
  final int start;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final columns = wide ? 2 : 1;
    Widget item(int index) {
      final track = tracks[index];
      final row = MusicTrackRow(
        track,
        key: ValueKey((track.provider, track.id)),
        onTap: () => music.start(tracks, index),
      );
      return index < 6 ? AppEntrance(index: index, child: row) : row;
    }

    return SliverList.builder(
      itemCount: (tracks.length - start + columns - 1) ~/ columns,
      itemBuilder: (context, i) {
        final index = start + i * columns;
        if (!wide) return item(index);
        return Row(
          children: [
            Expanded(child: item(index)),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: index + 1 < tracks.length
                  ? item(index + 1)
                  : const SizedBox.shrink(),
            ),
          ],
        );
      },
    );
  }
}

class _LoadingTracks extends StatelessWidget {
  const _LoadingTracks();

  @override
  Widget build(BuildContext context) {
    return KumaShimmer(
      enabled: !AppAnimations.disabled(context),
      child: Column(
        children: [
          for (var i = 0; i < 3; i++)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Row(
                children: [
                  ShimmerBox(width: 52, height: 52, radius: AppRadius.sm),
                  SizedBox(width: AppSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        ShimmerBox(height: 14),
                        SizedBox(height: AppSpacing.sm),
                        FractionallySizedBox(
                          widthFactor: .6,
                          child: ShimmerBox(height: 12),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.text,
    this.onRetry,
    this.error = false,
  });

  final Object icon;
  final String text;
  final bool error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: NovaFeedback(
      message: text,
      icon: icon,
      actionLabel: onRetry == null ? null : AppLocalizations.of(context).retry,
      onAction: onRetry,
      error: error,
      compact: true,
    ),
  );
}

class _StorageWarning extends StatelessWidget {
  const _StorageWarning();

  @override
  Widget build(BuildContext context) {
    final failed = context.select<MusicController, bool>(
      (music) => music.storageFailed,
    );
    return SliverToBoxAdapter(
      child: failed
          ? Semantics(
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpacing.md),
                child: Text(
                  AppLocalizations.of(context).musicSaveError,
                  style: context.appColors.typography.body.copyWith(
                    color: context.appColors.danger,
                  ),
                ),
              ),
            )
          : null,
    );
  }
}

class _DockClearance extends StatelessWidget {
  const _DockClearance();

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: SizedBox(height: NovaResponsive.shellBottomClearance(context)),
    );
  }
}
