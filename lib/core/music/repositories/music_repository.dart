import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/providers/lyrics_service.dart';
import 'package:kumaanime/core/music/providers/music_http_client.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/features/music/services/music_metadata_cache.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';

/// Keep successful siblings, but report the cause if none returned content.
class _ShelfFailures {
  Exception? first;
  bool blocked = false;

  Future<List<T>> collect<T>(Future<List<T>> request) async {
    try {
      return await request;
    } on YouTubeApiException catch (error) {
      blocked = blocked || error.blocksDiscovery;
      first ??= error;
    } on MusicRateLimitException catch (error) {
      blocked = true;
      first ??= error;
    } on http.ClientException catch (error) {
      first ??= error;
    } on IOException catch (error) {
      first ??= error;
    } on TimeoutException catch (error) {
      first ??= error;
    } on FormatException catch (error) {
      first ??= error;
    }
    return List<T>.empty();
  }

  List<T> finish<T>(List<T> items) {
    if (items.isEmpty && first != null) throw first!;
    return items;
  }
}

class MusicRepository {
  MusicRepository({
    YouTubeDataApiClient? dataApi,
    LyricsService? lyricsService,
    MusicMetadataCache? cache,
  }) : _cache = cache ?? MusicMetadataCache(),
       _dataApi = dataApi ?? YouTubeDataApiClient(),
       _lyrics = lyricsService ?? LyricsService() {
    _dataApi.useMetadataCache(_cache);
    _lyrics.useMetadataCache(_cache);
  }

  final MusicMetadataCache _cache;
  final YouTubeDataApiClient _dataApi;
  final LyricsService _lyrics;
  final _suggestions = <String, String>{};

  int get cacheEntries => _cache.length;
  bool get youtubeConfigured => _dataApi.isConfigured;
  ({
    int searches,
    int reads,
    bool searchBlocked,
    bool readBlocked,
    DateTime resetsAt,
  })
  get quota => _dataApi.quota;

  void configureCache({required int maxEntries, required bool dataSaver}) =>
      _cache.configure(maxEntries: maxEntries, dataSaver: dataSaver);

  void clearCache() {
    _cache.clear();
    _suggestions.clear();
  }

  void _remember(String value) {
    final key = value.trim().toLowerCase();
    if (key.isEmpty) return;
    _suggestions.remove(key);
    _suggestions[key] = value;
    if (_suggestions.length > 128) _suggestions.remove(_suggestions.keys.first);
  }

  void _rememberTracks(Iterable<MusicTrack> tracks) {
    if (!_cache.isCurrent) return;
    for (final track in tracks.take(20)) {
      _remember(track.title);
      _remember(track.artist);
    }
  }

  Future<List<MusicTrack>> loadShelfTracks(
    String query, {
    bool refresh = false,
  }) => _cache.request(() async {
    final q = query.trim();
    final tracks = q.isEmpty
        ? MusicTrendingService.curate(
            await _dataApi.fetchTrendingMusic(maxResults: 50, refresh: refresh),
          )
        : await _dataApi.searchMusic(q, refresh: refresh);
    _rememberTracks(tracks);
    return tracks;
  });

  /// Browse real channel collections without spending search.list quota on
  /// every launch. Fetch their tracks only when the listener opens a card.
  Future<List<MusicAlbum>> featuredCollections(
    List<MusicTrack> tracks, {
    bool refresh = false,
  }) => _cache.request(() async {
    if (tracks.isEmpty) return const <MusicAlbum>[];
    final ids = <String>{};
    for (final track in tracks) {
      if (track.isYouTube && track.artistId != null) ids.add(track.artistId!);
      if (ids.length >= (_cache.dataSaver ? 1 : 3)) break;
    }
    final failures = _ShelfFailures();
    final groups = await Future.wait(
      ids.map(
        (id) =>
            failures.collect(_dataApi.channelPlaylists(id, refresh: refresh)),
      ),
    );
    final result = <MusicAlbum>[];
    final seen = <String>{};
    for (
      var row = 0;
      result.length < 15 && groups.any((list) => row < list.length);
      row++
    ) {
      for (final list in groups) {
        if (row < list.length && seen.add(list[row].id)) result.add(list[row]);
      }
    }
    return failures.finish(result);
  });

  /// The main track list already shows the chart. Prefer discoveries over
  /// recent listens, but keep a small artist catalog useful for returning fans.
  Future<List<MusicShelf>> loadHomeShelves({
    List<MusicTrack> history = const [],
    List<MusicTrack> favorites = const [],
    Map<String, int> playCounts = const {},
    List<MusicTrack>? chart,
    bool refresh = false,
  }) => _cache.request(() async {
    _rememberTracks(favorites);
    _rememberTracks(history);
    if (history.isEmpty && favorites.isEmpty) return const <MusicShelf>[];
    List<MusicTrack> active(List<MusicTrack> tracks) =>
        tracks.where(MusicTrendingService.allowed).toList(growable: false);
    final listens = active(history);
    final likes = active(favorites);
    if (listens.isEmpty && likes.isEmpty) return const <MusicShelf>[];
    final artists = MusicRecommendationEngine.topAffinityArtists(
      history: listens,
      favorites: likes,
      playCounts: playCounts,
      limit: _cache.dataSaver ? 1 : 2,
    );
    if (artists.isEmpty) return const <MusicShelf>[];
    final seeds = [
      for (final artist in artists)
        listens.followedBy(likes).firstWhere((t) => t.artist.trim() == artist),
    ];
    final failures = _ShelfFailures();
    final trending =
        chart ?? await failures.collect(loadShelfTracks('', refresh: refresh));
    final excluded = {
      for (final track in trending.followedBy(seeds))
        (track.provider, track.id),
    };
    final recent = {
      for (final track in listens.take(20)) (track.provider, track.id),
    };
    final shelves = <MusicShelf>[];
    for (final seed in seeds) {
      if (failures.blocked) break;
      final candidates = await failures.collect(
        fetchRelatedSongs(seed, refresh: refresh),
      );
      final fresh = <MusicTrack>[];
      final repeats = <MusicTrack>[];
      for (final track in candidates) {
        final key = (track.provider, track.id);
        if (excluded.contains(key) || !MusicTrendingService.allowed(track))
          continue;
        (recent.contains(key) ? repeats : fresh).add(track);
        if (fresh.length == 15) break;
      }
      if (fresh.length < 3) fresh.addAll(repeats.take(15 - fresh.length));
      if (fresh.isEmpty) continue;
      excluded.addAll(fresh.map((t) => (t.provider, t.id)));
      shelves.add(
        MusicShelf(
          title: seed.artist,
          kind: MusicShelfKind.related,
          tracks: fresh,
        ),
      );
    }
    return failures.finish(shelves);
  });

  Future<List<MusicShelf>> loadExploreShelves({
    bool refresh = false,
  }) => _cache.request(() async {
    final failures = _ShelfFailures();
    final tracks = await failures.collect(
      loadShelfTracks('', refresh: refresh),
    );
    final other = failures.blocked
        ? const <MusicTrack>[]
        : MusicTrendingService.curate(
            await failures.collect(
              _dataApi.fetchTrendingMusic(regionCode: 'JP', refresh: refresh),
            ),
          );
    _rememberTracks(other);
    return failures.finish([
      if (tracks.isNotEmpty)
        MusicShelf(
          title: 'Indonesia',
          kind: MusicShelfKind.indonesia,
          tracks: tracks,
        ),
      if (other.isNotEmpty)
        MusicShelf(title: 'Japan', kind: MusicShelfKind.japan, tracks: other),
    ]);
  });

  Future<MusicSearchResult> searchAll(
    String query, {
    MusicSearchFilter filter = MusicSearchFilter.all,
    bool refresh = false,
    String? pageToken,
    Future<void>? abortTrigger,
  }) => _cache.request(() async {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return const MusicSearchResult(query: '');
    final result = await _dataApi.search(
      q,
      filter: filter,
      refresh: refresh,
      pageToken: pageToken,
      abortTrigger: abortTrigger,
    );
    if (!_cache.isCurrent) return result;
    _rememberTracks(result.songs.followedBy(result.videos));
    for (final artist in result.artists) {
      _remember(artist.name);
    }
    for (final collection in result.albums.followedBy(result.playlists)) {
      _remember(collection.title);
    }
    if (!result.isEmpty && !result.query.contains(RegExp(r'://|[/?]'))) {
      _remember(result.query);
    }
    return result;
  });

  /// There is no public YouTube autocomplete endpoint. Typeahead only uses
  /// real titles, artists and successful searches from this session.
  Future<List<String>> searchSuggestions(String input) async {
    final q = input.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return const [];
    final words = q.split(' ');
    final prefix = <String>[];
    final exactPhrase = <String>[];
    final other = <String>[];
    for (final entry in _suggestions.entries) {
      if (entry.key == q) continue;
      if (entry.key.startsWith(q)) {
        prefix.add(entry.value);
      } else if (entry.key.contains(q)) {
        exactPhrase.add(entry.value);
      } else if (words.length > 1 && words.every(entry.key.contains)) {
        other.add(entry.value);
      }
    }
    return prefix.reversed
        .followedBy(exactPhrase.reversed)
        .followedBy(other.reversed)
        .take(8)
        .toList(growable: false);
  }

  Future<MusicArtist?> fetchArtist(
    String artistId, {
    String? fallbackName,
  }) => _cache.request(() async {
    final id = artistId.trim();
    final name = fallbackName?.trim() ?? '';
    if (id.isNotEmpty) {
      final artist = await _dataApi.fetchArtist(id);
      if (artist != null) return artist;
    }
    if (name.isEmpty) return null;
    final results = await searchAll(name, filter: MusicSearchFilter.artists);
    for (final artist in results.artists) {
      if (artist.id == id || artist.name.toLowerCase() != name.toLowerCase())
        continue;
      final match = await _dataApi.fetchArtist(artist.id);
      if (match != null) return match;
    }
    return null;
  });

  Future<MusicAlbum?> fetchAlbumOrPlaylist(
    String browseId, {
    bool refresh = false,
  }) => _cache.request(
    () => _dataApi.fetchPlaylist(
      browseId.trim().replaceFirst(RegExp(r'^VL'), ''),
      refresh: refresh,
    ),
  );

  Future<List<MusicAlbum>> accountPlaylists(
    String accessToken, {
    Future<void>? abortTrigger,
  }) => _dataApi.accountPlaylists(accessToken, abortTrigger: abortTrigger);
  Future<MusicAlbum?> accountPlaylist(
    String id,
    String accessToken, {
    Future<void>? abortTrigger,
  }) => _dataApi.accountPlaylist(id, accessToken, abortTrigger: abortTrigger);

  Future<Map<String, MusicTrack>> refreshLibrary(
    Iterable<MusicTrack> saved,
  ) async {
    final cutoff = DateTime.now().toUtc().subtract(const Duration(days: 27));
    final stale = <String>{
      for (final track in saved)
        if (track.isYouTube && track.fetchedAt!.isBefore(cutoff)) track.id,
    };
    if (stale.isEmpty || !await _dataApi.configured()) return const {};
    final refreshed = await _dataApi.fetchVideosByIds(
      stale.toList(growable: false),
    );
    return {for (final track in refreshed) track.id: track};
  }

  Future<List<MusicTrack>> fetchRelatedSongs(
    MusicTrack track, {
    bool refresh = false,
  }) => _cache.request(() async {
    if (!track.isYouTube || !await _dataApi.configured()) {
      return const <MusicTrack>[];
    }
    final key = 'related:${track.provider}:${track.id}';
    return _cache.getOrLoad(
      key,
      () async {
        var channel = track.artistId;
        if (channel == null) {
          final metadata = await _dataApi.fetchVideosByIds([
            track.id,
          ], refresh: refresh);
          channel = metadata.firstOrNull?.artistId;
          if (channel == null) return const <MusicTrack>[];
        }
        return _dataApi.relatedUploads(channel, track.id, refresh: refresh);
      },
      ttl: const Duration(minutes: 10),
      refresh: refresh,
    );
  });

  Future<MusicRequestMetadata> fetchRequestMetadata(MusicTrack track) =>
      _cache.getOrLoad(
        'request:${track.provider}:${track.id}',
        () => track.isYouTube
            ? _dataApi.requestMetadata(track)
            : Future.error(
                const YouTubeApiException(YouTubeApiErrorKind.notFound),
              ),
        variesByDataSaver: false,
      );

  Future<LyricsData?> fetchLyrics(
    MusicTrack track, {
    bool forceRefresh = false,
  }) => _lyrics.fetchLyrics(track, forceRefresh: forceRefresh);

  void dispose() {
    _cache.clear();
    _dataApi.dispose();
    _lyrics.dispose();
    _suggestions.clear();
  }
}
