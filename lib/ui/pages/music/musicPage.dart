import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/controllers/music_discovery.dart';
import 'package:kumaanime/features/music/services/daily_mixes.dart';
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

class MusicPage extends StatefulWidget {
  const MusicPage({super.key});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  late final MusicDiscoveryController _selection;
  final ValueNotifier<List<String>> _suggestions = ValueNotifier(const []);

  @override
  void initState() {
    super.initState();
    _selection = MusicDiscoveryController(
      context.read<MusicController>().repository,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    _suggestions.dispose();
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
    _suggestions.value = const [];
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

  void _chooseSource(MusicSourceType source) {
    if (_selection.value.source == source) return;
    _suggestions.value = const [];
    _selection.changeSource(source, _search.text);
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

  // AppSearchField owns the debounce and cancels it on submit, clear and disposal.
  void _find(String value, {bool submit = false}) {
    if (value != _search.text) return;
    final query = value.trim();
    _select(query.isEmpty ? MusicSection.trending : MusicSection.search);
    if (query.length < 2 || submit) return;
    final request = _selection.value;
    unawaited(
      context.read<MusicController>().repository.searchSuggestions(query).then((
        items,
      ) {
        if (mounted &&
            request == _selection.value &&
            _search.text.trim() == query) {
          _suggestions.value = items;
        }
      }),
    );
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
              final search = AppSearchField(
                compact: true,
                hint:
                    width <
                        MediaQuery.textScalerOf(context).scale(14) * 13 +
                            AppSpacing.touchTarget +
                            AppSpacing.md
                    ? loc.searchTitle
                    : loc.musicFindContent,
                controller: _search,
                margin: EdgeInsets.zero,
                onChanged: _find,
                onSubmitted: (value) => _find(value, submit: true),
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
                                    MusicSourcePicker(
                                      source: selection.source,
                                      onChanged: _chooseSource,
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
                          valueListenable: _suggestions,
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
                                    source: selection.source,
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
                                  _HomeShelvesSliver(
                                    future: selection.homeShelves!,
                                    onRetry: _refresh,
                                  )
                                else if (selection.results != null)
                                  _Discovery(
                                    key: ValueKey((
                                      selection.source,
                                      selection.shelf,
                                    )),
                                    results: selection.results!,
                                    source: selection.source,
                                    home:
                                        selection.shelf ==
                                        MusicSection.trending,
                                    wide: wide,
                                    onRetry: _refresh,
                                    onSelect: _openLibrary,
                                  )
                                else
                                  _Library(shelf: selection.shelf, wide: wide),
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

class _Discovery extends StatefulWidget {
  const _Discovery({
    super.key,
    required this.results,
    required this.source,
    required this.home,
    required this.wide,
    required this.onRetry,
    required this.onSelect,
  });

  final ValueChanged<MusicSection> onSelect;
  final Future<List<MusicTrack>> results;
  final MusicSourceType source;
  final bool home;
  final bool wide;
  final VoidCallback onRetry;

  @override
  State<_Discovery> createState() => _DiscoveryState();
}

class _DiscoveryState extends State<_Discovery> {
  List<MusicTrack> _last = const [];

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    return FutureBuilder<List<MusicTrack>>(
      future: widget.results,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        final tracks = snapshot.data ?? _last;
        if (!loading && snapshot.hasData) _last = tracks;
        final error = snapshot.error;
        final unavailable =
            error is YouTubeApiException && error.blocksDiscovery;
        return SliverMainAxisGroup(
          slivers: [
            if (widget.home)
              SliverToBoxAdapter(
                child: _ChartHeading(
                  source: widget.source,
                  onRefresh: loading || error != null || tracks.isEmpty
                      ? null
                      : widget.onRetry,
                ),
              ),
            if (loading && tracks.isEmpty)
              const SliverToBoxAdapter(child: _LoadingTracks()),
            if (!loading && (error != null || tracks.isEmpty))
              _Message(
                icon: error == null ? AppIcons.search01 : NovaIcons.music,
                error: error != null,
                text: error == null
                    ? loc.musicEmpty
                    : musicErrorMessage(loc, error),
                onRetry: widget.onRetry,
              ),
            if (tracks.isNotEmpty) ...[
              SliverToBoxAdapter(
                child: _Spotlight(
                  track: tracks.first,
                  onPlay: () => music.start(tracks, 0),
                ),
              ),
              if (widget.home && tracks.length > 1)
                SliverToBoxAdapter(
                  child: _QuickPicks(tracks: tracks, start: 1),
                ),
              if (!widget.home) _Tracks(tracks, wide: widget.wide, start: 1),
            ],
            if (widget.home &&
                (tracks.isNotEmpty || (!loading && !unavailable)))
              _Personalized(source: widget.source, tracks: tracks),
            if (widget.home) ...[
              SliverToBoxAdapter(
                child: _LibraryShelf(onSelect: widget.onSelect),
              ),
              const SliverToBoxAdapter(child: _FavoriteArtists()),
              const SliverToBoxAdapter(child: _DailyRail()),
              SliverToBoxAdapter(child: _SpeedDial(source: widget.source)),
              if (tracks.length > 12) ...[
                SliverToBoxAdapter(
                  child: AppSectionHeading(title: loc.musicTrend, gutter: 0),
                ),
                _Tracks(tracks, wide: widget.wide, start: 12),
              ],
            ],
            if (!widget.home && tracks.isNotEmpty)
              SliverToBoxAdapter(
                child: Text(
                  tracks.first.isAudius ? 'Audius' : 'YouTube',
                  style: context.appColors.typography.caption,
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ChartHeading extends StatelessWidget {
  const _ChartHeading({required this.source, required this.onRefresh});
  final MusicSourceType source;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: AppSpacing.touchTarget),
      child: Row(
        children: [
          Expanded(
            child: Semantics(
              header: true,
              child: Text(loc.musicTrend, style: type.title),
            ),
          ),
          Text(
            source == MusicSourceType.audius ? 'Audius' : 'YouTube',
            style: type.caption,
          ),
          if (onRefresh != null)
            AppIconButton(
              tooltip: loc.cbRefresh,
              icon: AppIcons.refresh,
              iconSize: AppIconSize.sm,
              color: context.appColors.textSub,
              onPressed: onRefresh,
            ),
        ],
      ),
    );
  }
}

class _Personalized extends StatelessWidget {
  const _Personalized({required this.source, required this.tracks});
  final MusicSourceType source;
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final revision = context.select((MusicController m) => m.tasteRevision);
    final youtube = source == MusicSourceType.youtube;
    final hasSeeds =
        music.history.any((t) => t.isYouTube == youtube) ||
        music.favorites.any((t) => t.isYouTube == youtube);
    if (tracks.isEmpty && !hasSeeds) return const SliverToBoxAdapter();
    final seeds = !hasSeeds
        ? tracks
        : [
            ...music.speedDial().where((t) => t.isYouTube == youtube).take(2),
            ...tracks,
          ];
    final key = (revision, tracks);
    return SliverMainAxisGroup(
      slivers: [
        if (seeds.isNotEmpty)
          SliverToBoxAdapter(
            child: _ChannelPlaylists(key: ValueKey(key), tracks: seeds),
          ),
        if (hasSeeds)
          _TasteShelves(key: ValueKey(key), source: source, tracks: tracks),
      ],
    );
  }
}

class _TasteShelves extends StatefulWidget {
  const _TasteShelves({super.key, required this.source, required this.tracks});
  final MusicSourceType source;
  final List<MusicTrack> tracks;
  @override
  State<_TasteShelves> createState() => _TasteShelvesState();
}

class _TasteShelvesState extends State<_TasteShelves> {
  late final _music = context.read<MusicController>();
  late Future<List<MusicShelf>> _shelves = _load();

  Future<List<MusicShelf>> _load() => _music.repository.loadHomeShelves(
    source: widget.source,
    history: _music.history,
    favorites: _music.favorites,
    chart: widget.tracks,
  );

  @override
  Widget build(BuildContext context) => _HomeShelvesSliver(
    future: _shelves,
    onRetry: () => setState(() {
      _shelves = _load()..ignore();
    }),
    compact: true,
  );
}

class _DailyRail extends StatelessWidget {
  const _DailyRail();

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    context.select((MusicController m) => m.tasteRevision);
    final id = Localizations.localeOf(context).languageCode == 'id';
    if (music.history.length + music.favorites.length < 6)
      return const SizedBox.shrink();
    final mixes = DailyMixes.build(
      history: music.history,
      favorites: music.favorites,
      playCounts: music.playCounts,
      day: DateTime.now(),
      indonesian: id,
    );
    if (mixes.isEmpty) return const SizedBox.shrink();
    return MusicShelfRail(
      shelf: MusicShelf(
        title: AppLocalizations.of(context).musicMadeForYou,
        albums: mixes,
      ),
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
        final albums = snapshot.data;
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
            subtitle: widget.tracks.first.isAudius ? 'Audius' : 'YouTube',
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

class _SpeedDial extends StatelessWidget {
  const _SpeedDial({required this.source});
  final MusicSourceType source;

  @override
  Widget build(BuildContext context) {
    context.select((MusicController m) => m.tasteRevision);
    final music = context.read<MusicController>();
    if (music.history.length + music.favorites.length < 3) {
      return const SizedBox.shrink();
    }
    final youtube = source == MusicSourceType.youtube;
    final tracks = music
        .speedDial()
        .where((track) => track.isYouTube == youtube)
        .toList(growable: false);
    if (tracks.length < 3) return const SizedBox.shrink();
    return MusicShelfRail(
      shelf: MusicShelf(
        title: AppLocalizations.of(context).musicSpeedDial,
        tracks: tracks,
      ),
    );
  }
}

class _HomeShelvesSliver extends StatelessWidget {
  const _HomeShelvesSliver({
    required this.future,
    required this.onRetry,
    this.compact = false,
  });

  final Future<List<MusicShelf>> future;
  final VoidCallback onRetry;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<MusicShelf>>(
      future: future,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          if (compact)
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          return const SliverToBoxAdapter(child: _LoadingTracks());
        }
        final shelves = snap.data ?? const <MusicShelf>[];
        final loc = AppLocalizations.of(context);
        final title = loc.musicRecommendedTracks;
        if (shelves.isEmpty) {
          if (compact) {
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

        if (compact) {
          return SliverToBoxAdapter(
            child: MusicShelfRail(
              shelf: MusicShelf(
                title: title,
                subtitle: shelves.map((s) => s.title).join(' · '),
                tracks: [for (final shelf in shelves) ...shelf.tracks],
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
    required this.source,
    required this.query,
    required this.filter,
    required this.wide,
    required this.onFilterChanged,
    required this.onRetry,
  });

  final Future<MusicSearchResult> future;
  final MusicSourceType source;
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
        if (source == MusicSourceType.youtube)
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
            if (snap.connectionState != ConnectionState.done) {
              return const SliverToBoxAdapter(child: _LoadingTracks());
            }
            final res = snap.data;
            if (res == null || res.isEmpty) {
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
                  if (filter == MusicSearchFilter.all ||
                      filter == MusicSearchFilter.songs ||
                      filter == MusicSearchFilter.playlists)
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
                if (res.artists.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.only(bottom: AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            loc.musicArtists,
                            style: context.appColors.typography.subtitle,
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          for (final a
                              in filter == MusicSearchFilter.artists
                                  ? res.artists
                                  : res.artists.take(3))
                            AppAnimatedCard(
                              margin: const EdgeInsets.only(
                                bottom: AppSpacing.xs,
                              ),
                              padding: const EdgeInsets.all(AppSpacing.sm),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => MusicArtistPage(
                                    artistId: a.id,
                                    source: source,
                                    artistName: a.name,
                                    thumbnail: a.thumbnail,
                                  ),
                                ),
                              ),
                              child: Row(
                                children: [
                                  FluentPoster(
                                    url: a.thumbnail,
                                    width: 48,
                                    height: 48,
                                    radius: 24,
                                  ),
                                  const SizedBox(width: AppSpacing.md),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          a.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: context
                                              .appColors
                                              .typography
                                              .bodyStrong,
                                        ),
                                        if (a.subscribers != null)
                                          Text(
                                            a.subscribers!,
                                            style: context
                                                .appColors
                                                .typography
                                                .caption,
                                          ),
                                      ],
                                    ),
                                  ),
                                  AppIcon(
                                    AppIcons.arrowRight01,
                                    size: AppIconSize.md,
                                    color: context.appColors.textSub,
                                  ),
                                ],
                              ),
                            ),
                        ],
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
        final side = (bounds.maxWidth * .36).clamp(96.0, 148.0);
        final art = track.isYouTube
            ? FluentPoster(
                url: track.art,
                width: wide ? 216 : 120,
                height: wide ? 122 : 70,
                radius: AppRadius.sm,
              )
            : TrackCover(track, size: side, radius: AppRadius.sm);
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
          padding: const EdgeInsets.all(AppSpacing.md),
          onTap: onPlay,
          semanticsLabel: '${loc.musicPlay} · ${track.title}',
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
        );
      },
    );
  }
}

class _Library extends StatelessWidget {
  const _Library({required this.shelf, required this.wide});

  final MusicSection shelf;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    if (shelf == MusicSection.playlists) {
      context.select((MusicController m) => m.playlistsRevision);
      final entries = music.playlists.entries.toList(growable: false);
      return SliverMainAxisGroup(
        slivers: [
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
    }

    final favorites = shelf == MusicSection.favorites;
    context.select<MusicController, (int, MusicTrack?)>((m) {
      final tracks = favorites ? m.favorites : m.history;
      return (tracks.length, tracks.firstOrNull);
    });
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
                  onPressed: () async {
                    final clear = await AppDialog.confirm(
                      context,
                      title: '${loc.musicClearHistory}?',
                      body: loc.musicRemoveHistoryHint,
                      confirmLabel: loc.stgClear,
                      danger: true,
                    );
                    if (context.mounted && clear) {
                      music.clearHistory();
                      AppNotification.success(loc.musicHistoryRemoved);
                    }
                  },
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
