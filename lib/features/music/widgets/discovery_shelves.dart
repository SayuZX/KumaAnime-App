part of '../../../ui/pages/music/musicPage.dart';

class _Discovery extends StatefulWidget {
  const _Discovery({
    super.key,
    required this.results,
    required this.home,
    required this.wide,
    required this.onRetry,
    required this.onSelect,
  });

  final ValueChanged<MusicSection> onSelect;
  final Future<List<MusicTrack>> results;
  final bool home;
  final bool wide;
  final VoidCallback onRetry;

  @override
  State<_Discovery> createState() => _DiscoveryState();
}

class _DiscoveryState extends State<_Discovery> {
  List<MusicTrack> _last = const [];
  DateTime? _received;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final music = context.read<MusicController>();
    context.select(
      (MusicController m) => (m.tasteRevision, m.playlistsRevision),
    );
    return FutureBuilder<List<MusicTrack>>(
      future: widget.results,
      builder: (context, snapshot) {
        final loading = snapshot.connectionState != ConnectionState.done;
        if (!loading && snapshot.hasData && !identical(snapshot.data, _last)) {
          _last = snapshot.requireData;
          _received = DateTime.now();
        }
        final error = snapshot.error;
        final blocked = error is YouTubeApiException && error.blocksDiscovery;
        return ListenableBuilder(
          listenable: music.taste,
          builder: (context, _) {
            final day = DateTime.now();
            final fresh =
                _received != null &&
                day.difference(_received!) < const Duration(minutes: 5);
            final candidates = fresh ? _last : const <MusicTrack>[];
            final profile = MusicAffinity(
              taste: music.taste,
              history: music.history,
              favorites: music.favorites,
              playlists: music.playlists.values,
              playCounts: music.playCounts,
            );
            // Filter the regional chart without changing its editorial order.
            final tracks = widget.home
                ? candidates.where(music.taste.includes).toList(growable: false)
                : profile.recommend(candidates);
            return SliverMainAxisGroup(
              slivers: [
                if (widget.home)
                  SliverToBoxAdapter(
                    child: _ChartHeading(
                      tracks: tracks,
                      onRefresh: loading || error != null || tracks.isEmpty
                          ? null
                          : widget.onRetry,
                    ),
                  )
                else
                  SliverToBoxAdapter(
                    child: Text(
                      loc.discoveryPicks,
                      style: context.appColors.typography.caption,
                    ),
                  ),
                if (loading && tracks.isEmpty)
                  const SliverToBoxAdapter(child: _LoadingTracks()),
                if (!loading && (error != null || tracks.isEmpty))
                  _Message(
                    icon: error == null ? AppIcons.search01 : NovaIcons.music,
                    error: error != null,
                    text: error != null
                        ? musicErrorMessage(loc, error)
                        : candidates.isEmpty
                        ? loc.musicEmpty
                        : loc.discoveryFiltered,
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
                  if (!widget.home)
                    _Tracks(tracks, wide: widget.wide, start: 1),
                ],
                if (widget.home) ...[
                  if (!blocked && !loading && tracks.isNotEmpty)
                    _Personalized(profile: profile, tracks: tracks),
                  SliverToBoxAdapter(
                    child: _LibraryShelf(onSelect: widget.onSelect),
                  ),
                  SliverToBoxAdapter(
                    child: _SmartPlaylists(trending: tracks, home: true),
                  ),
                  const SliverToBoxAdapter(child: _FavoriteArtists()),
                  if (tracks.length > 2)
                    _EditorialShelves(
                      tracks: tracks,
                      profile: profile,
                      day: day,
                    ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

class _ChartHeading extends StatelessWidget {
  const _ChartHeading({required this.tracks, required this.onRefresh});
  final List<MusicTrack> tracks;
  final VoidCallback? onRefresh;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  child: Text(loc.discoveryIndonesia, style: type.title),
                ),
                Text(loc.discoveryPicks, style: type.caption),
              ],
            ),
          ),
          if (tracks.length > 12)
            AppIconButton(
              tooltip: loc.discoveryShowAll,
              icon: NovaIcons.chevronRight,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => MusicCollectionPage(
                    browseId: 'mix:indonesia',
                    initialTitle: loc.discoveryIndonesia,
                    initialSubtitle: loc.discoveryPicks,
                    initialTracks: tracks,
                  ),
                ),
              ),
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
  const _Personalized({required this.profile, required this.tracks});
  final MusicAffinity profile;
  final List<MusicTrack> tracks;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    final taste = profile.taste;
    final seeds = <MusicTrack>[
      if (taste.useLibrary) ...music.speedDial().where(taste.includes).take(2),
      ...tracks,
    ];
    final key = ValueKey(
      Object.hashAll(
        seeds.map((t) => t.artistId).whereType<String>().toSet().take(3),
      ),
    );
    final history = <MusicTrack>[];
    final favorites = <MusicTrack>[];
    if (taste.useLibrary && profile.personalized) {
      history.addAll(music.history.where(taste.includes).take(30));
      favorites.addAll(music.favorites.where(taste.includes).take(30));
      favorites.addAll(
        music.playlists.values
            .expand((items) => items)
            .where(taste.includes)
            .take(10),
      );
    }
    return SliverMainAxisGroup(
      slivers: [
        if (history.isNotEmpty || favorites.isNotEmpty)
          _TasteShelves(
            // Listening weights can change without changing the catalog seeds.
            key: ValueKey((
              Object.hashAll(history.map((track) => track.id)),
              Object.hashAll(favorites.map((track) => track.id)),
              Object.hashAll(tracks.map((track) => track.id)),
            )),
            history: history,
            favorites: favorites,
            tracks: tracks,
            profile: profile,
          ),
        SliverToBoxAdapter(
          child: _ChannelPlaylists(key: key, tracks: seeds),
        ),
      ],
    );
  }
}

class _TasteShelves extends StatefulWidget {
  const _TasteShelves({
    super.key,
    required this.history,
    required this.favorites,
    required this.tracks,
    required this.profile,
  });
  final MusicAffinity profile;
  final List<MusicTrack> history;
  final List<MusicTrack> favorites;
  final List<MusicTrack> tracks;
  @override
  State<_TasteShelves> createState() => _TasteShelvesState();
}

class _TasteShelvesState extends State<_TasteShelves> {
  late Future<List<MusicShelf>> _shelves = _load();

  Future<List<MusicShelf>> _load() =>
      context.read<MusicController>().repository.loadHomeShelves(
        history: widget.history,
        favorites: widget.favorites,
        playCounts: context.read<MusicController>().playCounts,
        chart: widget.tracks,
      );

  @override
  Widget build(BuildContext context) => _HomeShelvesSliver(
    future: _shelves,
    onRetry: () => setState(() {
      _shelves = _load()..ignore();
    }),
    profile: widget.profile,
  );
}

class _SmartPlaylists extends StatelessWidget {
  const _SmartPlaylists({this.trending = const [], this.home = false});
  final List<MusicTrack> trending;
  final bool home;

  @override
  Widget build(BuildContext context) {
    final music = context.read<MusicController>();
    context.select(
      (MusicController m) => (m.tasteRevision, m.playlistsRevision),
    );
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: music.taste,
      builder: (context, _) {
        final mixes = DailyMixes.smart(
          loc: loc,
          history: music.history,
          favorites: music.favorites,
          playlists: music.playlists.values,
          playCounts: music.playCounts,
          trending: trending,
          taste: music.taste,
          day: DateTime.now(),
        );
        if (home) {
          mixes.removeWhere(
            (mix) => const {
              'mix:liked',
              'mix:recent',
              'mix:added',
              'mix:most',
              'mix:indonesia',
            }.contains(mix.id),
          );
        }
        if (mixes.isEmpty) return const SizedBox.shrink();
        return MusicShelfRail(
          shelf: MusicShelf(
            title: home ? loc.musicMadeForYou : loc.discoverySmart,
            albums: mixes,
          ),
        );
      },
    );
  }
}

class _EditorialShelves extends StatelessWidget {
  const _EditorialShelves({
    required this.tracks,
    required this.profile,
    required this.day,
  });
  final List<MusicTrack> tracks;
  final MusicAffinity profile;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final pools = <MusicGenre, List<MusicTrack>>{};
    final recent = <MusicTrack>[];
    final weekly = <MusicTrack>[];
    final loved = <MusicTrack>[];
    for (final track in tracks.skip(1)) {
      for (final tag in MusicTrendingService.genres(track)) {
        (pools[tag] ??= []).add(track);
      }
      if (MusicTrendingService.publishedWithin(track, day, 7)) {
        weekly.add(track);
      } else if (MusicTrendingService.publishedWithin(track, day, 30)) {
        recent.add(track);
      }
      if (profile.personalized && profile.affinity(track) > 0) loved.add(track);
    }
    final shelves = <MusicShelf>[];
    final placed = <String>{};
    void add(String title, List<MusicTrack> candidates) {
      if (candidates.length < 2 || shelves.length >= 6) return;
      final matches = candidates
          .where((t) => !placed.contains(t.id))
          .take(12)
          .toList();
      if (matches.length < 2) return;
      placed.addAll(matches.map((t) => t.id));
      shelves.add(
        MusicShelf(title: title, tracks: matches, subtitle: 'YouTube'),
      );
    }

    if (loved.length >= 2) {
      add(loc.musicRecommendedTracks, profile.recommend(loved, curated: true));
    }
    add(loc.discoveryNewWeek, weekly);
    if (weekly.length < 2) recent.insertAll(0, weekly);
    add(loc.discoveryNewReleases, recent);
    for (final genre in MusicGenre.values) {
      if (genre == MusicGenre.lateNight && day.hour >= 5 && day.hour < 21)
        continue;
      if (genre == MusicGenre.soundtrack) continue;
      final items = pools[genre];
      if (items != null) add(_genreName(loc, genre), items);
    }
    add(loc.discoverySoundtrack, pools[MusicGenre.soundtrack] ?? const []);
    if (tracks.length > 12) add(loc.discoveryFresh, tracks.sublist(12));
    return SliverList.builder(
      itemCount: shelves.length,
      itemBuilder: (context, i) => MusicShelfRail(shelf: shelves[i]),
    );
  }
}
