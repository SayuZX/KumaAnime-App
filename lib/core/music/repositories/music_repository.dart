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
    MusicCatalog? audiusCatalog,
    YouTubeDataApiClient? dataApi,
    LyricsService? lyricsService,
  }) : audius = audiusCatalog ?? MusicCatalog(),
       _dataApi =
           dataApi ??
           YouTubeDataApiClient(
             apiKey: audiusCatalog?.usesInjectedClient == true ? '' : null,
           ),
       _lyrics = lyricsService ?? LyricsService() {
    _dataApi.useMetadataCache(_cache);
    _lyrics.useMetadataCache(_cache);
  }

  final MusicCatalog audius;
  final YouTubeDataApiClient _dataApi;
  final LyricsService _lyrics;
  final _suggestions = <String, String>{};

  MusicMetadataCache get _cache => audius.metadataCache;
  int get cacheEntries => _cache.length;

  Future<bool> _useVideo(MusicSourceType? source) async {
    if (source == MusicSourceType.audius) return false;
    if (!await _dataApi.configured()) {
      throw const YouTubeApiException(YouTubeApiErrorKind.notConfigured);
    }
    return true;
  }

  bool get youtubeConfigured => _dataApi.isConfigured;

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
    MusicSourceType? source,
    bool refresh = false,
  }) => _cache.request(() async {
    final q = query.trim();
    final List<MusicTrack> tracks;
    if (await _useVideo(source)) {
      tracks = q.isEmpty
          ? await _dataApi.fetchTrendingMusic(refresh: refresh)
          : await _dataApi.searchMusic(q, refresh: refresh);
    } else {
      tracks = await audius.load(q, refresh: refresh);
    }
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
    if (tracks.first.isAudius) {
      final lists = await audius.publicPlaylists(refresh: refresh);
      return [
        for (final item in lists)
          MusicAlbum(
            id: 'audius:${item.id}',
            title: item.name,
            artist: item.author,
            thumbnail: item.artwork,
            isPlaylist: true,
          ),
      ];
    }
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
    MusicSourceType? source,
    List<MusicTrack> history = const [],
    List<MusicTrack> favorites = const [],
    List<MusicTrack>? chart,
    bool refresh = false,
  }) => _cache.request(() async {
    _rememberTracks(favorites);
    _rememberTracks(history);
    if (history.isEmpty && favorites.isEmpty) return const <MusicShelf>[];
    final youtube = source != MusicSourceType.audius;
    List<MusicTrack> active(List<MusicTrack> tracks) => tracks
        .where((track) => track.isYouTube == youtube)
        .toList(growable: false);
    final listens = active(history);
    final likes = active(favorites);
    if (listens.isEmpty && likes.isEmpty) return const <MusicShelf>[];
    await _useVideo(source);
    final artists = MusicRecommendationEngine.topAffinityArtists(
      history: listens,
      favorites: likes,
      limit: youtube && !_cache.dataSaver ? 2 : 1,
    );
    if (artists.isEmpty) return const <MusicShelf>[];
    final seeds = [
      for (final artist in artists)
        listens.followedBy(likes).firstWhere((t) => t.artist.trim() == artist),
    ];
    final failures = _ShelfFailures();
    final trending =
        chart ??
        await failures.collect(
          loadShelfTracks('', source: source, refresh: refresh),
        );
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
        if (excluded.contains(key)) continue;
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
    MusicSourceType? source,
    bool refresh = false,
  }) => _cache.request(() async {
    final youtube = await _useVideo(source);
    final failures = _ShelfFailures();
    final tracks = await failures.collect(
      loadShelfTracks('', source: source, refresh: refresh),
    );
    final other = failures.blocked
        ? const <MusicTrack>[]
        : await failures.collect(
            youtube
                ? _dataApi.fetchTrendingMusic(
                    regionCode: 'JP',
                    refresh: refresh,
                  )
                : loadShelfTracks(
                    'anime ost',
                    source: source,
                    refresh: refresh,
                  ),
          );
    if (youtube) _rememberTracks(other);
    return failures.finish([
      if (tracks.isNotEmpty)
        MusicShelf(
          title: youtube ? 'Indonesia' : 'Audius',
          kind: youtube ? MusicShelfKind.indonesia : MusicShelfKind.audius,
          tracks: tracks,
        ),
      if (other.isNotEmpty)
        MusicShelf(
          title: youtube ? 'Japan' : 'Anime OST',
          kind: youtube ? MusicShelfKind.japan : MusicShelfKind.soundtrack,
          tracks: other,
        ),
    ]);
  });

  Future<MusicSearchResult> searchAll(
    String query, {
    MusicSourceType? source,
    MusicSearchFilter filter = MusicSearchFilter.all,
    bool refresh = false,
  }) => _cache.request(() async {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return const MusicSearchResult(query: '');
    final MusicSearchResult result;
    if (await _useVideo(source)) {
      result = await _dataApi.search(q, filter: filter, refresh: refresh);
    } else if (filter == MusicSearchFilter.all ||
        filter == MusicSearchFilter.songs) {
      result = MusicSearchResult(
        query: q,
        songs: await audius.load(q, refresh: refresh),
      );
    } else {
      return MusicSearchResult(query: q);
    }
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
    MusicSourceType? source,
  }) => _cache.request(() async {
    final id = artistId.trim();
    final name = fallbackName?.trim() ?? '';
    if (await _useVideo(source)) {
      if (id.isNotEmpty) {
        final artist = await _dataApi.fetchArtist(id);
        if (artist != null) return artist;
      }
      if (name.isEmpty) return null;
      final results = await searchAll(name, filter: MusicSearchFilter.artists);
      for (final artist in results.artists) {
        if (artist.id == id ||
            artist.name.toLowerCase() != name.toLowerCase()) {
          continue;
        }
        final match = await _dataApi.fetchArtist(artist.id);
        if (match != null) return match;
      }
      return null;
    }
    if (name.isEmpty) return null;
    final songs = await _audiusArtistTracks(name);
    if (songs.isEmpty) return null;
    return MusicArtist(
      id: id.isEmpty ? name : id,
      name: name,
      thumbnail: songs.first.art,
      topSongs: songs,
    );
  });

  Future<List<MusicTrack>> _audiusArtistTracks(
    String artist, {
    bool refresh = false,
  }) async {
    final tracks = await audius.load(artist, refresh: refresh);
    final label = artist.toLowerCase();
    return tracks
        .where((t) => t.artist.toLowerCase() == label)
        .toList(growable: false);
  }

  Future<MusicAlbum?> fetchAlbumOrPlaylist(String browseId) =>
      _cache.request(() async {
        if (browseId.startsWith('audius:')) {
          final tracks = await audius.playlistTracks(browseId.substring(7));
          return MusicAlbum(
            id: browseId,
            title: '',
            artist: 'Audius',
            isPlaylist: true,
            tracks: tracks,
          );
        }
        if (browseId.trim().isEmpty) return null;
        await _useVideo(MusicSourceType.youtube);
        return _dataApi.fetchPlaylist(
          browseId.trim().replaceFirst(RegExp(r'^VL'), ''),
        );
      });

  Future<List<MusicTrack>> fetchRelatedSongs(
    MusicTrack track, {
    bool refresh = false,
  }) => _cache.request(() async {
    if (track.isYouTube && !await _dataApi.configured()) {
      return const <MusicTrack>[];
    }
    final key = 'related:${track.provider}:${track.id}';
    return _cache.getOrLoad(
      key,
      () async {
        if (track.isAudius) {
          final related = await audius.related(track);
          if (related.isNotEmpty) return related;
          final tracks = await _audiusArtistTracks(
            track.artist,
            refresh: refresh,
          );
          return tracks.where((t) => t.id != track.id).toList(growable: false);
        }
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
            : audius.requestMetadata(track),
        variesByDataSaver: false,
      );

  Future<LyricsData?> fetchLyrics(
    MusicTrack track, {
    bool forceRefresh = false,
  }) => _lyrics.fetchLyrics(track, forceRefresh: forceRefresh);

  void dispose() {
    audius.dispose();
    _dataApi.dispose();
    _lyrics.dispose();
    _suggestions.clear();
  }
}
