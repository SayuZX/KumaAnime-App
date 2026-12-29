import 'dart:async';

import 'package:collection/collection.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/commons/titleNormalizer.dart';

import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/core/anime/providers/sourceMatch.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/utils.dart';
import 'package:kumaanime/core/data/animeSpecificPreference.dart';
import 'package:kumaanime/core/data/preferences.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/ui/models/providers/historyDetails.dart';
import 'package:kumaanime/core/database/anilist/login.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/sources.dart';

class InfoProvider extends ChangeNotifier {
  final int id;
  InfoProvider(this.id, {WatchHistory? history})
    : _history = history ?? WatchHistory.instance;

  final WatchHistory _history;
  int _historyRequest = 0;
  bool _disposed = false;
  int _trackerProgress = 0;
  int get trackerProgress => _trackerProgress;
  int? _resumeIndex;
  int get nextEpisode => epLinks.isEmpty
      ? 0
      : (_resumeIndex ?? watched).clamp(0, epLinks.length - 1);

  late DatabaseInfo _data;

  final sourceManager = SourceManager.instance;

  // Will be set in _init()
  late ProviderDetails _selectedSource;

  String? _foundName;
  String? _manualSearchQuery;
  String? _sourceAnimeId;
  String? _sourceAnimeTitle;
  String? _sourceAnimeProvider;

  MediaStatus? _mediaListStatus;

  List<EpisodeDetails> _epLinks = [];
  List<VideoStream> _streamSources = [];
  List<Map<String, String>> _qualities = [];
  List<List<Map<String, dynamic>>> _visibleEpList = [];
  List<AlternateDatabaseId> _altDatabases = [];

  int _currentPageIndex = 0;
  int _watched = 0;
  int _viewMode = 0;

  // Index of episode selected
  int? _selectedEpisodeToLoadStreams;
  int _episodeLoadGeneration = 0;
  Future<void> _preferenceWrites = Future<void>.value();

  Map<int, double> _lastWatchedDurationMap = const {};

  bool _started = false;
  bool _epSearcherror = false;
  bool _loggedIn = false;
  bool _dataLoaded = false;
  bool _infoPage = true;
  bool _infoLoadError = false;
  bool _preferDubs = false;

  // Getters
  bool get infoLoadError => _infoLoadError;
  bool get started => _started;
  bool get epSearcherror => _epSearcherror;
  bool get loggedIn => _loggedIn;
  bool get dataLoaded => _dataLoaded;
  bool get infoPage => _infoPage;
  bool get preferDubs => _preferDubs;

  Map<int, double> get lastWatchedDurationMap => _lastWatchedDurationMap;
  double episodeFraction(int number) =>
      (_lastWatchedDurationMap[number] ?? 0) / 100;

  int get watched => _watched;
  int get viewMode => _viewMode;
  int get currentPageIndex => _currentPageIndex;
  int get viewModeIndexLength => 3;
  int? get selectedEpisodeToLoadStreams => _selectedEpisodeToLoadStreams;

  List<VideoStream> get streamSources => _streamSources;
  List<Map<String, String>> get qualities => _qualities;
  List<List<Map<String, dynamic>>> get visibleEpList => _visibleEpList;
  List<AlternateDatabaseId> get altDatabases => _altDatabases;
  List<EpisodeDetails> get epLinks => _epLinks;

  /// Current [MediaStatus] in the user's list
  MediaStatus? get mediaListStatus => _mediaListStatus;

  /// The name found from the search in the source
  String? get foundName => _foundName;
  String? get sourceAnimeId => _sourceAnimeId;

  /// Currently selected source
  ProviderDetails get selectedSource => _selectedSource;

  /// The Anime info
  DatabaseInfo get data => _data;

  bool _initCalled = false;

  String? aspProvider;

  set selectedSource(ProviderDetails val) {
    _selectedSource = val;
    if (aspProvider != val.identifier) {
      _queuePreferenceSave(
        AnimeSpecificPreference(preferredProvider: val.identifier),
      );
      aspProvider = val.identifier;
    }
    // we just using this condition for validation (too lazy to add a field for it)
    sourceManager.useInbuiltProviders = selectedSource.version == "0.0.0.0";
    notifyListeners();
  }

  void _queuePreferenceSave(AnimeSpecificPreference preference) {
    _preferenceWrites = _preferenceWrites
        .then((_) => saveAnimeSpecificPreference(id.toString(), preference))
        .catchError((Object err) {
          Logs.app.log('[INFO] preference save failed: $err');
        });
  }

  set viewMode(int newIndex) {
    _viewMode = newIndex;
    UserPreferences.saveUserPreferences(
      UserPreferencesModal(
        episodesViewMode: UserPreferencesModal.getViewModeEnum(newIndex),
      ),
    );
    notifyListeners();
  }

  set foundName(String? val) {
    _foundName = val;
    notifyListeners();
  }

  set epSearcherror(bool val) {
    _epSearcherror = val;
    notifyListeners();
  }

  set currentPageIndex(int val) {
    _currentPageIndex = val;
    notifyListeners();
  }

  set selectedEpisodeToLoadStreams(int? newIndex) {
    _selectedEpisodeToLoadStreams = newIndex;
    notifyListeners();
  }

  set preferDubs(bool val) {
    _preferDubs = val;
    UserPreferences.saveUserPreferences(UserPreferencesModal(preferDubs: val));
    paginate(epLinks);
    notifyListeners();
  }

  Future<void> init({WatchHistoryEntry? history}) async {
    if (_initCalled) throw StateError('The initialization was already done');
    _initCalled = true;
    _history.revision.addListener(getWatched);
    unawaited(getWatched());
    final asp = await getAnimeSpecificPreference(id.toString());
    if (_disposed) return;
    _manualSearchQuery = asp?.manualSearchQuery;
    _sourceAnimeId = asp?.sourceAnimeId;
    _sourceAnimeTitle = asp?.sourceAnimeTitle;
    _sourceAnimeProvider = asp?.sourceAnimeProvider;

    aspProvider = asp?.preferredProvider;

    // Set up sources.
    final sources = sourceManager.sources;
    final matchedSource = sources
        .where(
          (e) =>
              e.identifier ==
              (asp?.preferredProvider ??
                  currentUserSettings?.preferredProvider),
        )
        .firstOrNull; // pick provider from last selected provider or default one
    selectedSource = matchedSource != null
        ? matchedSource
        : (sources.isEmpty ? sourceManager.inbuiltSources[0] : sources[0]);

    if (history != null) {
      _data = HistoryDetails(history);
      _dataLoaded = true;
      unawaited(_getInfo(id));
    } else {
      await _getInfo(id);
    }
    if (_disposed || !_dataLoaded) return;
    await loadPreferences();
    if (!_disposed) await getEpisodes();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_historyRequest;
    ++_episodeLoadGeneration;
    _history.revision.removeListener(getWatched);
    super.dispose();
  }

  /// Fetch preferences
  Future<void> loadPreferences() async {
    final preferences = await UserPreferences.getUserPreferences();
    _viewMode = UserPreferencesModal.getViewModeIndex(
      preferences.episodesViewMode ?? EpisodeViewModes.tile,
    );
    _preferDubs = preferences.preferDubs ?? false;

    if (!_disposed) notifyListeners();
  }

  Future<void> getWatched() async {
    final request = ++_historyRequest;
    final key = WatchHistory.catalogKey(id);
    try {
      final (entry, percentages) = await (
        _history.find(key),
        _history.percentages(key),
      ).wait;
      if (_disposed || request != _historyRequest) return;
      final previous = _resumeIndex ?? _watched;
      _started = entry != null;
      _watched = entry?.watched ?? 0;
      _resumeIndex = entry != null && entry.canResume
          ? entry.episode! - 1
          : null;
      _lastWatchedDurationMap = percentages;
      if (previous != (_resumeIndex ?? _watched) && epLinks.isNotEmpty)
        paginate(epLinks);
      notifyListeners();
    } catch (error) {
      if (_disposed || request != _historyRequest) return;
      AppNotification.error("Couldn't fetch watch progress.");
      Logs.app.log('[INFO] Reading local history failed: $error');
    }
  }

  Future<void> removeHistory() async {
    final entry = await _history.find(WatchHistory.catalogKey(id));
    if (entry != null) await _history.remove(entry);
  }

  Future<void> _getInfo(int id) async {
    final s = _altDatabases.toSet();
    Future<List<AlternateDatabaseId>>? simklFuture;

    try {
      if (currentUserSettings?.database == Databases.anilist &&
          await AniListLogin().isAnilistLoggedIn()) {
        if (_disposed) return;
        // Only the external tracker uses alternate account bindings.
        simklFuture = () async {
          try {
            final res = await DatabaseHandler(database: Databases.simkl)
                .search("https://anilist.co/anime/$id");
            if (res.isEmpty) return <AlternateDatabaseId>[];
            final info = await DatabaseHandler(database: Databases.simkl)
                .getAnimeInfo(res[0].id);
            return info.alternateDatabases;
          } catch (err) {
            Logs.app.log("[INFO] couldnt fetch simkl data. ${err.toString()}");
            if (currentUserSettings?.showErrors ?? false) {
              AppNotification.error("Couldnt fetch simkl data");
            }
            return <AlternateDatabaseId>[];
          }
        }();
      }

      final futures = await Future.wait([
        DatabaseHandler().getAnimeInfo(id),
        if (simklFuture != null) simklFuture,
      ]);

      if (_disposed) return;
      final info = futures[0] as DatabaseInfo;
      _loggedIn = simklFuture != null;
      s.addAll(info.alternateDatabases);
      s.addAll(
        futures.length > 1
            ? futures[1] as List<AlternateDatabaseId>
            : <AlternateDatabaseId>[],
      );
      _altDatabases = s.toList();
      _dataLoaded = true;
      _data = info;
      _mediaListStatus = assignItemEnum(data.mediaListStatus);
      _trackerProgress = data.mediaListProgress ?? 0;
      notifyListeners();
    } catch (err) {
      Logs.app.log('[INFO] Catalog metadata failed: $err');
      if (_disposed || _dataLoaded) return;
      if (currentUserSettings?.showErrors == true)
        AppNotification.error(err.toString());
      _infoLoadError = true;
      notifyListeners();
    }
  }

  void paginate(List<EpisodeDetails> links) {
    const pageSize = 24;
    _epLinks = links;
    _visibleEpList = [[]];
    _currentPageIndex = 0;
    final target = nextEpisode;
    for (final (index, episode) in links.indexed) {
      if (_preferDubs && episode.hasDub != true) continue;
      if (_visibleEpList.last.length == pageSize) _visibleEpList.add([]);
      if (index == target) _currentPageIndex = _visibleEpList.length - 1;
      _visibleEpList.last.add({'realIndex': index, 'epLink': episode});
    }
  }

  Future<_EpisodeResolution?> _searchEpisodesIn(
    ProviderDetails source,
    List<String> queries,
  ) async {
    sourceManager.useInbuiltProviders = source.version == "0.0.0.0";

    if (_sourceAnimeProvider == source.identifier &&
        (_sourceAnimeId?.isNotEmpty ?? false)) {
      try {
        final links = await sourceManager.getAnimeEpisodes(
          source.identifier,
          _sourceAnimeId!,
          dub: _preferDubs,
        );
        if (links.isNotEmpty) {
          return _EpisodeResolution(
            links: links,
            animeId: _sourceAnimeId!,
            title: _sourceAnimeTitle ?? _manualSearchQuery,
          );
        }
      } catch (err) {
        Logs.app.log(
          '[INFO] stored binding ${source.identifier}:$_sourceAnimeId failed: $err',
        );
      }
    }

    final batches = <List<Map<String, String?>>>[];
    for (final query in queries.take(5)) {
      final results = await sourceManager.searchInSource(
        source.identifier,
        query,
      );
      if (results.isNotEmpty) batches.add(results);
    }
    final results = SourceSearchMatcher.mergeResults(batches);
    final match = SourceSearchMatcher.confidentMatch(results, queries);
    final alias = match?.result['alias']?.trim();
    if (alias == null || alias.isEmpty) return null;

    final links = await sourceManager.getAnimeEpisodes(
      source.identifier,
      alias,
      dub: _preferDubs,
    );
    if (links.isEmpty) return null;
    return _EpisodeResolution(
      links: links,
      animeId: alias,
      title: match?.result['name'],
    );
  }

  Future<void> _rememberResolution(
    ProviderDetails source,
    _EpisodeResolution resolution, {
    String? manualSearchQuery,
  }) async {
    _sourceAnimeId = resolution.animeId;
    _sourceAnimeTitle = resolution.title;
    _sourceAnimeProvider = source.identifier;
    _foundName = resolution.title;
    if (manualSearchQuery != null) _manualSearchQuery = manualSearchQuery;
    _queuePreferenceSave(
      AnimeSpecificPreference(
        manualSearchQuery: manualSearchQuery,
        preferredProvider: source.identifier,
        sourceAnimeId: resolution.animeId,
        sourceAnimeTitle: resolution.title,
        sourceAnimeProvider: source.identifier,
      ),
    );
    await _preferenceWrites;
  }

  Future<bool> useSourceSearchResult(Map<String, String?> result) async {
    final alias = result['alias']?.trim() ?? '';
    final title = result['name']?.trim() ?? '';
    if (alias.isEmpty) return false;

    final generation = ++_episodeLoadGeneration;
    final source = selectedSource;
    sourceManager.useInbuiltProviders = source.version == "0.0.0.0";
    try {
      final links = await sourceManager.getAnimeEpisodes(
        source.identifier,
        alias,
        dub: _preferDubs,
      );
      if (generation != _episodeLoadGeneration || links.isEmpty) return false;
      final resolution = _EpisodeResolution(
        links: links,
        animeId: alias,
        title: title.isEmpty ? alias : title,
      );
      await _rememberResolution(
        source,
        resolution,
        manualSearchQuery: resolution.title,
      );
      if (generation != _episodeLoadGeneration) return false;
      _epSearcherror = false;
      paginate(links);
      notifyListeners();
      return true;
    } catch (err) {
      Logs.app.log('[INFO] manual source binding failed: $err');
      if (generation == _episodeLoadGeneration) {
        _epSearcherror = true;
        notifyListeners();
      }
      return false;
    }
  }

  Future<void> getEpisodes() async {
    final generation = ++_episodeLoadGeneration;
    _foundName = null;
    _epSearcherror = false;
    notifyListeners();

    final queries = TitleNormalizer.candidateTitles(
      title: data.title,
      synonyms: data.synonyms.map((value) => value?.toString()).toList(),
      fallback: _manualSearchQuery,
    );
    if (_manualSearchQuery?.trim().isNotEmpty ?? false) {
      queries
        ..removeWhere(
          (query) =>
              query.toLowerCase() == _manualSearchQuery!.trim().toLowerCase(),
        )
        ..insert(0, _manualSearchQuery!.trim());
    }

    final seen = <String>{};
    final candidates = <ProviderDetails>[
      selectedSource,
      ...sourceManager.sources,
      ...sourceManager.inbuiltSources,
    ].where((s) => seen.add(s.identifier)).toList();

    for (final source in candidates) {
      if (generation != _episodeLoadGeneration) return;
      try {
        final resolution = await _searchEpisodesIn(source, queries);
        if (resolution == null) continue;
        if (generation != _episodeLoadGeneration) return;
        if (selectedSource.identifier != source.identifier)
          selectedSource = source;
        await _rememberResolution(source, resolution);
        if (generation != _episodeLoadGeneration) return;
        paginate(resolution.links);
        notifyListeners();
        return;
      } catch (err) {
        Logs.app.log(
          '[INFO] source ${source.identifier} failed: ${err.toString()}',
        );
      }
    }

    if (generation != _episodeLoadGeneration) return;
    _epSearcherror = true;
    notifyListeners();
    if (currentUserSettings?.showErrors ?? false) {
      AppNotification.warning("No source returned episodes for this title.");
    }
  }

  static IconData getTrackerIcon(MediaStatus? status) => switch (status) {
    MediaStatus.CURRENT => Icons.movie_outlined,
    MediaStatus.PLANNING => Icons.calendar_month_outlined,
    MediaStatus.COMPLETED => Icons.done_all_rounded,
    MediaStatus.DROPPED => Icons.close_rounded,
    _ => Icons.add_rounded,
  };

  void refreshListStatus(String? status, int progress) {
    if (_disposed) return;
    _mediaListStatus = assignItemEnum(status);
    _trackerProgress = progress;
    notifyListeners();
  }
}

class _EpisodeResolution {
  final List<EpisodeDetails> links;
  final String animeId;
  final String? title;

  const _EpisodeResolution({
    required this.links,
    required this.animeId,
    required this.title,
  });
}
