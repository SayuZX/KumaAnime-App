import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/providers/lyrics_service.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/features/music/services/music_metadata_cache.dart';

const _seed = 'seed_song01';
const _other = 'next_song02';

http.Response _json(Object value, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(value)), status);

http.Response _items(List<Object> items) => _json({'items': items});

Map<String, Object> _video(String id) => {
  'id': id,
  'snippet': {
    'title': 'Night $id',
    'channelTitle': 'Artist',
    'channelId': 'UC$id',
    'categoryId': '10',
    'thumbnails': {
      'high': {'url': 'https://example.org/high.jpg'},
      'medium': {'url': 'https://example.org/medium.jpg'},
    },
  },
  'contentDetails': {'duration': 'PT3M'},
  'status': {'embeddable': true, 'privacyStatus': 'public'},
};

MusicRepository _repository({
  required Future<http.Response> Function(http.Request) youtube,
  Future<http.Response> Function(http.Request)? lyrics,
  String apiKey = 'test-only',
}) {
  final repo = MusicRepository(
    dataApi: YouTubeDataApiClient(apiKey: apiKey, client: MockClient(youtube)),
    lyricsService: LyricsService(
      client: MockClient(lyrics ?? (_) async => fail('Unexpected lyrics call')),
    ),
  );
  addTearDown(repo.dispose);
  return repo;
}

void main() {
  test(
    'an expired entry is refreshed once even when two callers race',
    () async {
      var now = DateTime.utc(2026, 1, 1);
      final cache = MusicMetadataCache(now: () => now);
      var requests = 0;
      Future<String> load() =>
          cache.getOrLoad('playlist', () async => 'version ${++requests}');
      expect(await load(), 'version 1');
      now = now.add(const Duration(minutes: 4));
      expect(await load(), 'version 1');
      now = now.add(const Duration(minutes: 1));
      expect(await Future.wait([load(), load()]), ['version 2', 'version 2']);
      expect(requests, 2);
    },
  );

  test('even long-lived metadata expires within 30 days', () async {
    var now = DateTime.utc(2026, 1, 1);
    final cache = MusicMetadataCache(now: () => now);
    await cache.getOrLoad(
      'channel',
      () async => 'old',
      ttl: const Duration(days: 60),
    );
    now = now.add(const Duration(days: 30));
    expect(await cache.getOrLoad('channel', () async => 'updated'), 'updated');
  });

  test('shrinking the shared budget retains recent charts and expires the least recent entry', () async {
    var charts = 0;
    var lyricCalls = 0;
    final repo = _repository(
      youtube: (request) async {
        if (request.url.path.endsWith('/search')) return _items([]);
        charts++;
        return _items([_video(_seed)]);
      },
      lyrics: (_) async {
        lyricCalls++;
        return _json({'plainLyrics': 'A line'});
      },
    );
    final track = (await repo.loadShelfTracks('')).single;
    await repo.fetchLyrics(track);
    for (var i = 0; i < 31; i++) {
      await repo.searchAll('query $i');
    }
    await repo.loadShelfTracks('');
    repo.configureCache(maxEntries: 32, dataSaver: false);
    expect(repo.cacheEntries, 32);
    await repo.loadShelfTracks('');
    await repo.fetchLyrics(track);
    expect((charts, lyricCalls), (1, 2));
    expect(await repo.searchSuggestions('night'), isNotEmpty);
    repo.clearCache();
    expect(repo.cacheEntries, 0);
    expect(await repo.searchSuggestions('night'), isEmpty);
    await repo.loadShelfTracks('');
    await repo.fetchLyrics(track);
    expect((charts, lyricCalls), (2, 3));
  });

  test(
    'clearing during search also detaches video hydration and suggestions',
    () async {
      final started = Completer<void>();
      final ready = Completer<void>();
      var searches = 0;
      var videos = 0;
      final repo = _repository(
        youtube: (request) async {
          if (request.url.path.endsWith('/search')) {
            if (++searches == 1) {
              started.complete();
              await ready.future;
            }
            return _items([
              {
                'id': {'videoId': _seed},
              },
            ]);
          }
          videos++;
          return _items([_video(_seed)]);
        },
      );
      final beforeClear = repo.searchAll('night');
      await started.future;
      repo.clearCache();
      ready.complete();
      expect((await beforeClear).songs.single.id, _seed);
      expect(repo.cacheEntries, 0);
      expect(await repo.searchSuggestions('ni'), isEmpty);
      await repo.searchAll('night');
      expect((searches, videos), (2, 2));
    },
  );

  test('late chart responses cannot replace a post-clear request', () async {
    final started = Completer<void>();
    final first = Completer<http.Response>();
    var calls = 0;
    final repo = _repository(
      youtube: (_) async {
        if (++calls == 1) {
          started.complete();
          return first.future;
        }
        return _items([_video(_other)]);
      },
    );
    final stale = repo.loadShelfTracks('');
    await started.future;
    repo.clearCache();
    expect((await repo.loadShelfTracks('')).single.id, _other);
    first.complete(_items([_video(_seed)]));
    expect((await stale).single.id, _seed);
    expect((await repo.loadShelfTracks('')).single.id, _other);
    expect(calls, 2);
  });

  test('data saver requests smaller pages and covers without changing playback identity', () async {
    final limits = <int>[];
    final repo = _repository(
      youtube: (request) async {
        final params = request.url.queryParameters;
        limits.add(int.parse(params['maxResults']!));
        if (limits.length == 2) {
          expect(params['fields'], contains('medium/url'));
        }
        return _items([_video(_seed)]);
      },
    );
    final normal = (await repo.loadShelfTracks('')).single;
    repo.configureCache(maxEntries: 96, dataSaver: true);
    final saving = (await repo.loadShelfTracks('')).single;
    expect(saving.art, endsWith('medium.jpg'));
    expect(normal.art, endsWith('high.jpg'));
    expect(saving.source, normal.source);
    expect(limits.last, lessThan(limits.first));
  });

  test(
    'metered lyrics skip the fuzzy search unless explicitly retried',
    () async {
      final paths = <String>[];
      final repo = _repository(
        youtube: (_) async => fail('Unexpected YouTube call'),
        lyrics: (request) async {
          paths.add(request.url.path);
          if (request.url.path == '/api/get') return _json({}, 404);
          return _json([
            {'plainLyrics': 'A line'},
          ]);
        },
      );
      final track = MusicTrack.youtube(
        videoId: _seed,
        artist: 'Artist',
        title: 'Night',
      )!;
      repo.configureCache(maxEntries: 32, dataSaver: true);
      expect(await repo.fetchLyrics(track), isNull);
      expect(paths, ['/api/get']);
      final retry = await repo.fetchLyrics(track, forceRefresh: true);
      expect(retry?.plainLyrics, 'A line');
      expect((await repo.fetchLyrics(track))?.plainLyrics, 'A line');
      expect(paths, ['/api/get', '/api/get', '/api/search']);
    },
  );
  test(
    'only normal mode expands a sparse channel to its featured uploads',
    () async {
      var featuredCalls = 0;
      final repo = _repository(
        youtube: (request) async {
          final params = request.url.queryParameters;
          switch (request.url.pathSegments.last) {
            case 'channels':
              return _items([
                {
                  'contentDetails': {
                    'relatedPlaylists': {'uploads': 'UU${params['id']}'},
                  },
                },
              ]);
            case 'playlistItems':
              final id = params['playlistId']!.endsWith(_seed) ? _seed : _other;
              return _items([
                {
                  'contentDetails': {'videoId': id},
                },
              ]);
            case 'videos':
              return _items([_video(params['id']!)]);
            case 'channelSections':
              featuredCalls++;
              return _items([
                {
                  'contentDetails': {
                    'channels': ['UC$_seed', 'UC$_other'],
                  },
                },
              ]);
            default:
              fail('Recommendations should not spend search quota');
          }
        },
      );
      final seed = MusicTrack.youtube(
        videoId: _seed,
        artist: 'Artist',
        artistId: 'UC$_seed',
        title: 'Night',
      )!;
      repo.configureCache(maxEntries: 96, dataSaver: true);
      expect(await repo.fetchRelatedSongs(seed), isEmpty);
      expect(featuredCalls, 0);
      repo.configureCache(maxEntries: 96, dataSaver: false);
      expect((await repo.fetchRelatedSongs(seed)).single.id, _other);
      expect(featuredCalls, 1);
    },
  );

  test('working recommendations survive a missing regional chart', () async {
    final repo = _repository(
      youtube: (request) async {
        final params = request.url.queryParameters;
        return switch (request.url.pathSegments.last) {
          'videos' when params.containsKey('chart') => _json({}, 404),
          'channels' => _items([
            {
              'contentDetails': {
                'relatedPlaylists': {'uploads': 'UUmusic'},
              },
            },
          ]),
          'channelSections' => _items([]),
          'playlistItems' => _items([
            {
              'contentDetails': {'videoId': _other},
            },
          ]),
          'videos' => _items([_video(_other)]),
          _ => fail('Recommendations should use channel curation'),
        };
      },
    );
    final seed = MusicTrack.youtube(
      videoId: _seed,
      title: 'Day',
      artist: 'Artist',
      artistId: 'UCmusic',
    )!;
    final shelves = await repo.loadHomeShelves(favorites: [seed]);
    expect(shelves.single.tracks.single.id, _other);
  });

  test('YouTube recommendations do not hide authorization failures', () async {
    final seed = MusicTrack.youtube(
      videoId: _seed,
      artist: 'Artist',
      title: 'Night',
    )!;
    final offline = _repository(
      apiKey: '',
      youtube: (_) async => fail('No API key'),
    );
    expect(await offline.fetchRelatedSongs(seed), isEmpty);
    final denied = _repository(youtube: (_) async => _json({}, 401));
    await expectLater(
      denied.loadHomeShelves(history: [seed]),
      throwsA(
        isA<YouTubeApiException>().having(
          (error) => error.kind,
          'kind',
          YouTubeApiErrorKind.invalidKey,
        ),
      ),
    );
  });
}
