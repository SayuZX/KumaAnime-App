import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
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

class MusicPage extends StatefulWidget {
  const MusicPage({super.key});

  @override
  State<MusicPage> createState() => _MusicPageState();
}

class _MusicPageState extends State<MusicPage> {
  final _search = TextEditingController();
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
    _suggestions.dispose();
    _selection.dispose();
    _search.dispose();
    super.dispose();
  }

  String _greeting(AppLocalizations loc) {
    final hour = DateTime.now().hour;
    if (hour < 5 || hour >= 22)
      return loc.localeName.startsWith('id') ? 'Larut malam' : 'Late night';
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

  void _chooseSource(MusicSourceType source) {
    if (_selection.value.source == source) return;
    _suggestions.value = const [];
    _selection.changeSource(source, _search.text);
  }

  void _refresh() => _selection.refresh(_search.text);

  // AppSearchField owns the debounce and cancels it on submit, clear and disposal.
  void _find(String value) {
    if (value != _search.text) return;
    final query = value.trim();
    _select(query.isEmpty ? MusicSection.trending : MusicSection.search);
    if (query.length < 2) return;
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
              final gutter = bounds.maxWidth < 540
                  ? 20.0
                  : AppSpacing.gutter(bounds.maxWidth);
              final width = bounds.maxWidth - 2 * gutter;
              final wide = width >= 680;
              final search = AppSearchField(
                hint: loc.musicSearch,
                controller: _search,
                margin: EdgeInsets.zero,
                onChanged: _find,
                onSubmitted: _find,
              );
              return CustomScrollView(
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
                                          fontSize: bounds.maxWidth < 365
                                              ? 27
                                              : 31,
                                          height: 1.1,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: -.8,
                                        ),
                                  ),
                                ),
                              ),
                              if (wide) Expanded(flex: 2, child: search),
                              const SizedBox(width: 8),
                              ValueListenableBuilder<MusicSelection>(
                                valueListenable: _selection,
                                builder: (_, selection, _) => MusicSourcePicker(
                                  source: selection.source,
                                  onChanged: _chooseSource,
                                ),
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: context.appColors.layer,
                                  borderRadius: BorderRadius.circular(32),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ValueListenableBuilder<MusicSelection>(
                                      valueListenable: _selection,
                                      builder: (_, selection, _) =>
                                          selection.results == null &&
                                              selection.homeShelves == null &&
                                              selection.richSearch == null
                                          ? const SizedBox.shrink()
                                          : AppIconButton(
                                              tooltip: loc.retry,
                                              icon: AppIcons.refresh,
                                              onPressed: _refresh,
                                            ),
                                    ),
                                    AppIconButton(
                                      tooltip: loc.localeName.startsWith('id')
                                          ? 'Pengaturan musik'
                                          : 'Music settings',
                                      icon: Icons.settings_outlined,
                                      onPressed: () => openMusicSettings(
                                        context,
                                        context.read<MusicController>(),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!wide)
                          SliverToBoxAdapter(
                            child: Padding(
                              padding: const EdgeInsets.only(top: 14),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(28),
                                child: search,
                              ),
                            ),
                          ),
                        // Live search suggestions pills (OpenTune typeahead)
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
                                  height: AppSpacing.touchTarget,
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
                                if (selection.shelf == MusicSection.trending) ...[
                                  const SliverToBoxAdapter(
                                    child: _ListeningShelf(),
                                  ),
                                  const SliverToBoxAdapter(child: _DailyRail()),
                                ],
                                if (selection.richSearch != null)
                                  _RichSearchSliver(
                                    future: selection.richSearch!,
                                    source: selection.source,
                                    filter: selection.filter,
                                    wide: wide,
                                    onFilterChanged: (f) =>
                                        _select(MusicSection.search, filter: f),
                                    onRetry: _refresh,
                                  )
                                else if (selection.shelf == MusicSection.explore &&
                                    selection.homeShelves != null)
                                  _HomeShelvesSliver(
                                    future: selection.homeShelves!,
                                    onRetry: _refresh,
                                  )
                                else if (selection.results != null)
                                  _Discovery(
                                    results: selection.results!,
                                    showSpeedDial:
                                        selection.shelf == MusicSection.trending,
                                    wide: wide,
                                    onRetry: _refresh,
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
    final counts = context.select<MusicController, (int, int, int)>(
      (m) => (m.favorites.length, m.history.length, m.playlists.length),
    );
    final library = [
      (
        MusicSection.favorites,
        loc.msgStickerFavorites,
        AppIcons.favourite,
        counts.$1,
      ),
      (MusicSection.history, loc.dlTabHistory, AppIcons.clock01, counts.$2),
      (MusicSection.playlists, loc.musicPlaylists, AppIcons.listView, counts.$3),
    ];
    final categories = [
      (MusicSection.trending, loc.musicTrend),
      (MusicSection.explore, loc.musicExplore),
      (MusicSection.soundtrack, 'Anime OST'),
      (MusicSection.opening, 'Opening'),
      (MusicSection.ending, 'Ending'),
    ];
    final colors = context.appColors;
    Widget chip(MusicSection shelf, String label, {Object? icon, int? count}) {
      final active = shelf == selected;
      final ink = active ? colors.background : colors.text;
      return Padding(
        padding: const EdgeInsetsDirectional.only(end: 8),
        child: Semantics(
          selected: active,
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(28),
            onTap: () => onSelect(shelf),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Center(
                child: AnimatedContainer(
                  duration: AppAnimations.disabled(context)
                      ? Duration.zero
                      : AppAnimations.normal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: active ? colors.text : colors.layer,
                    borderRadius: BorderRadius.circular(28),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        AppIcon(icon, color: ink, size: 17),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        label,
                        style: colors.typography.bodyStrong.copyWith(
                          color: ink,
                          fontSize: 13,
                        ),
                      ),
                      if (count != null && count > 0) ...[
                        const SizedBox(width: 6),
                        Text(
                          '$count',
                          style: colors.typography.caption.copyWith(color: ink),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10, bottom: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (shelf, label) in categories.take(2)) chip(shelf, label),
            for (final (shelf, label, icon, count) in library)
              chip(shelf, label, icon: icon, count: count),
            for (final (shelf, label) in categories.skip(2)) chip(shelf, label),
          ],
        ),
      ),
    );
  }
}

class _Discovery extends StatelessWidget {
  const _Discovery({
    required this.results,
    required this.showSpeedDial,
    required this.wide,
    required this.onRetry,
  });

  final Future<List<MusicTrack>> results;
  final bool showSpeedDial;
  final bool wide;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    return FutureBuilder<List<MusicTrack>>(
      future: results,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const SliverToBoxAdapter(child: _LoadingTracks());
        }
        if (snapshot.hasError) {
          return _Message(
            icon: AppIcons.wifiDisconnected01,
            text: musicErrorMessage(loc, snapshot.error),
            action: AppButton.secondary(label: loc.retry, onPressed: onRetry),
          );
        }
        final tracks = snapshot.requireData;
        if (tracks.isEmpty) {
          return _Message(
            icon: AppIcons.search01,
            text: loc.musicEmpty,
            action: AppButton.secondary(label: loc.retry, onPressed: onRetry),
          );
        }

        return SliverMainAxisGroup(
          slivers: [
            if (showSpeedDial)
              _TrendingHighlights(
                key: ValueKey(results),
                tracks: tracks,
                onRetry: onRetry,
              )
            else
              SliverToBoxAdapter(
                child: _Spotlight(
                  track: tracks.first,
                  onPlay: () => music.start(tracks, 0),
                ),
              ),
            if (showSpeedDial && tracks.length > 12)
              SliverToBoxAdapter(
                child: AppSectionHeading(title: loc.musicTrend, gutter: 0),
              ),
            if (!showSpeedDial || tracks.length > 12)
              _Tracks(tracks, wide: wide, start: showSpeedDial ? 12 : 1),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  tracks.first.isAudius ? 'Audius' : 'YouTube',
                  style: context.appColors.typography.caption,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _TrendingHighlights extends StatelessWidget {
  const _TrendingHighlights({
    super.key,
    required this.tracks,
    required this.onRetry,
  });

  final List<MusicTrack> tracks;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    context.select((MusicController m) => m.tasteRevision);
    final first = tracks.first;
    final dial = music
        .speedDial()
        .where((track) => track.provider == first.provider)
        .toList(growable: false);
    final showGrid = dial.length >= 3;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: showGrid
              ? _SpeedDialGrid(tracks: dial)
              : _Spotlight(track: first, onPlay: () => music.start(tracks, 0)),
        ),
        if (tracks.length > 1)
          SliverToBoxAdapter(
            child: _QuickPicks(tracks: tracks, start: showGrid ? 0 : 1),
          ),
        SliverToBoxAdapter(
          child: _ChannelPlaylists(tracks: tracks, dial: dial),
        ),
        if (dial.isNotEmpty)
          _TasteShelves(
            source: first.isAudius
                ? MusicSourceType.audius
                : MusicSourceType.youtube,
            onRetry: onRetry,
          ),
      ],
    );
  }
}

class _TasteShelves extends StatefulWidget {
  const _TasteShelves({required this.source, required this.onRetry});
  final MusicSourceType source;
  final VoidCallback onRetry;
  @override
  State<_TasteShelves> createState() => _TasteShelvesState();
}

class _TasteShelvesState extends State<_TasteShelves> {
  late final _music = context.read<MusicController>();
  late final _shelves = _music.repository.loadHomeShelves(
    source: widget.source,
    history: _music.history,
    favorites: _music.favorites,
  );

  @override
  Widget build(BuildContext context) => _HomeShelvesSliver(
    future: _shelves,
    onRetry: widget.onRetry,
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
        title: id ? 'Dibuat untukmu' : 'Made for you',
        albums: mixes,
      ),
    );
  }
}

class _ChannelPlaylists extends StatefulWidget {
  const _ChannelPlaylists({required this.tracks, required this.dial});
  final List<MusicTrack> tracks;
  final List<MusicTrack> dial;

  @override
  State<_ChannelPlaylists> createState() => _ChannelPlaylistsState();
}

class _ChannelPlaylistsState extends State<_ChannelPlaylists> {
  late final _collections = context.read<MusicController>().repository
      .featuredCollections(
        widget.dial.isEmpty
            ? widget.tracks
            : [...widget.dial.take(2), ...widget.tracks],
      );

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return FutureBuilder<List<MusicAlbum>>(
      future: _collections,
      builder: (context, snapshot) {
        final albums = snapshot.data;
        if (albums == null || albums.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.md),
          child: MusicShelfRail(
            shelf: MusicShelf(
              title:
                  '${loc.musicCollections} · ${widget.tracks.first.isAudius ? 'Audius' : 'YouTube'}',
              albums: albums,
            ),
          ),
        );
      },
    );
  }
}

class _SpeedDialGrid extends StatelessWidget {
  const _SpeedDialGrid({required this.tracks});

  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Text(
              Localizations.localeOf(context).languageCode == 'id'
                  ? 'Akses cepat'
                  : 'Speed dial',
              style: context.appColors.typography.title,
            ),
          ),
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: tracks.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: tracks.first.isYouTube
                  ? ((MediaQuery.sizeOf(context).width - 40) ~/ 128).clamp(1, 6)
                  : MediaQuery.sizeOf(context).width >= 700
                  ? 6
                  : 3,
              mainAxisSpacing: AppSpacing.sm,
              crossAxisSpacing: AppSpacing.sm,
              childAspectRatio: 1,
            ),
            itemBuilder: (context, i) {
              final track = tracks[i];
              return AppPressable(
                transparentSurface: true,
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () => music.start(tracks, i),
                onLongPress: () => showTrackContextSheet(context, music, track),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.md),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      LayoutBuilder(
                        builder: (context, bounds) =>
                            TrackCover(track, size: bounds.maxWidth, radius: 0),
                      ),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Colors.transparent,
                              Colors.black.withValues(alpha: 0.78),
                            ],
                            stops: const [0.45, 1.0],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 8,
                        right: 8,
                        bottom: 7,
                        child: Text(
                          track.title,
                          style: context.appColors.typography.caption.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 11.5,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

/// Renders OpenTune-style horizontal Home/Explore shelves (Personalized Mixes,
/// Albums, Playlists, Artists).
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
        if (shelves.isEmpty) {
          if (compact)
            return const SliverToBoxAdapter(child: SizedBox.shrink());
          return _Message(
            icon: AppIcons.wifiDisconnected01,
            text: snap.hasError
                ? musicErrorMessage(AppLocalizations.of(context), snap.error)
                : AppLocalizations.of(context).musicEmpty,
            action: AppButton.secondary(
              label: AppLocalizations.of(context).retry,
              onPressed: onRetry,
            ),
          );
        }

        return SliverList.builder(
          itemCount: compact ? shelves.length.clamp(0, 4) : shelves.length,
          itemBuilder: (context, index) =>
              MusicShelfRail(shelf: shelves[index]),
        );
      },
    );
  }
}

/// Multi-entity OpenTune Search results with filter chips (`All`, `Songs`,
/// `Videos`, `Albums`, `Artists`, `Playlists`).
class _RichSearchSliver extends StatelessWidget {
  const _RichSearchSliver({
    required this.future,
    required this.source,
    required this.filter,
    required this.wide,
    required this.onFilterChanged,
    required this.onRetry,
  });

  final Future<MusicSearchResult> future;
  final MusicSourceType source;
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
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.md),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final f in MusicSearchFilter.values) ...[
                      if (f != MusicSearchFilter.all)
                        const SizedBox(width: AppSpacing.xs),
                      FluentChip(
                        label: switch (f) {
                          MusicSearchFilter.all => loc.musicFilterAll,
                          MusicSearchFilter.songs => loc.musicSongs,
                          MusicSearchFilter.videos => loc.musicVideos,
                          MusicSearchFilter.albums => loc.musicAlbums,
                          MusicSearchFilter.artists => loc.musicArtists,
                          MusicSearchFilter.playlists => loc.musicPlaylists,
                        },
                        selected: filter == f,
                        onTap: () => onFilterChanged(f),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        FutureBuilder<MusicSearchResult>(
          future: future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SliverToBoxAdapter(child: _LoadingTracks());
            }
            if (snap.hasError) {
              return _Message(
                icon: AppIcons.wifiDisconnected01,
                text: musicErrorMessage(loc, snap.error),
                action: AppButton.secondary(
                  label: loc.retry,
                  onPressed: onRetry,
                ),
              );
            }
            final res = snap.data;
            if (res == null || res.isEmpty) {
              return _Message(icon: AppIcons.search01, text: loc.musicEmpty);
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
        final wide = bounds.maxWidth >= 540;
        final side = (bounds.maxWidth * .34).clamp(
          track.isYouTube ? 120.0 : 76.0,
          156.0,
        );
        return AppAnimatedCard(
          radius: AppRadius.xl,
          border: false,
          selected: active,
          padding: EdgeInsets.all(wide ? AppSpacing.lg : AppSpacing.md),
          onTap: onPlay,
          semanticsLabel: loc.musicPlay,
          child: Row(
            children: [
              TrackCover(track, size: side),
              SizedBox(width: wide ? AppSpacing.xl : AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: wide
                          ? context.appColors.typography.title
                          : context.appColors.typography.subtitle,
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      track.seconds > 0
                          ? '${track.artist} · ${musicTime(track.seconds)}'
                          : track.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.appColors.typography.bodySub,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        AppIconButton(
                          tooltip: loc.musicPlay,
                          icon: AppIcons.play,
                          size: AppSpacing.touchTarget,
                          iconSize: AppIconSize.lg,
                          filled: true,
                          onPressed: onPlay,
                        ),
                        TrackFavorite(track),
                        TrackMenu(track),
                      ],
                    ),
                  ],
                ),
              ),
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
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () async {
                    final name = await showCreatePlaylistDialog(context, music);
                    if (!context.mounted || name == null) return;
                    music.createPlaylist(name);
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MusicCollectionPage(
                          localPlaylistName: name,
                          initialTitle: name,
                        ),
                      ),
                    );
                  },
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
                return AppAnimatedCard(
                  key: ValueKey(entry.key),
                  margin: const EdgeInsets.only(bottom: AppSpacing.sm),
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => MusicCollectionPage(
                        localPlaylistName: entry.key,
                        initialTitle: entry.key,
                        initialThumbnail: entry.value.firstOrNull?.art ?? '',
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      PlaylistCollageCover(
                        name: entry.key,
                        tracks: entry.value,
                        size: 56,
                        radius: AppRadius.md,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              entry.key,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: context.appColors.typography.bodyStrong,
                            ),
                            Text(
                              entry.value.isEmpty
                                  ? '0 ${loc.musicSongs.toLowerCase()}'
                                  : '${entry.value.length} · ${entry.value.first.artist}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: context.appColors.typography.caption,
                            ),
                          ],
                        ),
                      ),
                      AppIcon(
                        AppIcons.arrowRight01,
                        color: context.appColors.textSub,
                        size: AppIconSize.md,
                      ),
                    ],
                  ),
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
                    final id = loc.localeName.startsWith('id');
                    final clear = await AppDialog.confirm(
                      context,
                      title: '${loc.musicClearHistory}?',
                      body: id
                          ? 'Riwayat dan jumlah pemutaran akan dihapus. Favorit dan playlist tetap tersimpan.'
                          : 'This clears history and play counts, not favorites or playlists.',
                      confirmLabel: loc.stgClear,
                      danger: true,
                    );
                    if (context.mounted && clear) {
                      music.clearHistory();
                      AppNotification.success(
                        id ? 'Riwayat dihapus.' : 'Listening history cleared.',
                      );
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
          const ShimmerBox(height: 148, radius: AppRadius.xl),
          const ShimmerBox(
            height: 16,
            margin: EdgeInsets.symmetric(vertical: AppSpacing.md),
          ),
          for (var i = 0; i < 5; i++)
            const ShimmerBox(
              height: 64,
              margin: EdgeInsets.only(bottom: AppSpacing.sm),
            ),
        ],
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final HugeIconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return SliverToBoxAdapter(
      child: AppEntrance(
        index: 0,
        child: AppCard(
          padding: const EdgeInsets.all(AppSpacing.xxl),
          child: Column(
            children: [
              AppIcon(
                icon,
                color: context.appColors.accent,
                size: AppIconSize.xl,
              ),
              const SizedBox(height: AppSpacing.md),
              Text(
                text,
                textAlign: TextAlign.center,
                style: context.appColors.typography.bodySub,
              ),
              if (action != null) ...[
                const SizedBox(height: AppSpacing.lg),
                action!,
              ],
            ],
          ),
        ),
      ),
    );
  }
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
    final playing = context.select<MusicController, bool>(
      (m) => m.current != null,
    );
    return SliverToBoxAdapter(
      child: SizedBox(
        height: NovaResponsive.shellBottomClearance(
          context,
          hasFloatingBar: playing,
        ),
      ),
    );
  }
}
