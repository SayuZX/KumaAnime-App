import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/providers/lyrics_service.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/features/music/controllers/music_discovery.dart';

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
};

http.Response _audius() => _json({
  'data': [
    for (final id in ['A', 'B'])
      {
        'id': id,
        'title': 'Day $id',
        'user': {'name': 'Artist'},
        'duration': 180,
        'permalink': '/artist/$id',
        'is_streamable': true,
        'is_stream_gated': false,
        'access': {'stream': true},
        'artwork': {
          '150x150': 'https://example.org/small.jpg',
          '480x480': 'https://example.org/large.jpg',
        },
      },
  ],
});

MusicRepository _repository({
  required Future<http.Response> Function(http.Request) youtube,
  Future<http.Response> Function(http.Request)? audius,
  Future<http.Response> Function(http.Request)? lyrics,
  String apiKey = 'test-only',
}) {
  final repo = MusicRepository(
    dataApi: YouTubeDataApiClient(apiKey: apiKey, client: MockClient(youtube)),
    audiusCatalog: MusicCatalog(
      client: MockClient(audius ?? (_) async => fail('Unexpected Audius call')),
    ),
    lyricsService: LyricsService(
      client: MockClient(lyrics ?? (_) async => fail('Unexpected lyrics call')),
    ),
  );
  addTearDown(repo.dispose);
  return repo;
}

void main() {
  test(
    'changing sources during a filtered search drops the old filter',
    () async {
      final pending = Completer<http.Response>();
      final repo = _repository(
        youtube: (request) async {
          if (request.url.path.endsWith('/search')) return pending.future;
          return _items([_video(_seed)]);
        },
        audius: (_) async => _audius(),
      );
      final discovery = MusicDiscoveryController(repo);
      addTearDown(discovery.dispose);
      await discovery.value.results!;
      discovery.select(
        MusicSection.search,
        'night',
        filter: MusicSearchFilter.videos,
      );
      final previous = discovery.value.richSearch!;
      discovery.changeSource(MusicSourceType.audius, '  day  ');
      final current = discovery.value;
      expect(current.filter, MusicSearchFilter.all);
      expect(current.query, 'day');
      expect((await current.richSearch!).songs.map((t) => t.id), ['A', 'B']);
      pending.complete(
        _items([
          {
            'id': {'videoId': _seed},
          },
        ]),
      );
      await previous;
      expect(discovery.value.source, MusicSourceType.audius);
      expect((await discovery.value.richSearch!).query, 'day');
      discovery.select(MusicSection.search, '   ');
      expect(discovery.value.shelf, MusicSection.trending);
      expect((await discovery.value.results!).first.isAudius, isTrue);
    },
  );

  test('explicit audio and YouTube catalogs stay isolated with valid YouTube credentials', () async {
    final calls = <String>[];
    final repo = _repository(
      youtube: (request) async {
        calls.add(request.url.pathSegments.last);
        return _items([_video(_seed)]);
      },
      audius: (request) async {
        calls.add(request.url.path);
        return _audius();
      },
    );
    final audio = await repo.loadShelfTracks(
      '',
      source: MusicSourceType.audius,
    );
    expect(audio.every((t) => t.isAudius), isTrue);
    expect(
      (await repo.searchAll(
        'night',
        source: MusicSourceType.audius,
      )).songs.first.isAudius,
      isTrue,
    );
    expect(
      (await repo.fetchArtist(
        '',
        fallbackName: 'Artist',
        source: MusicSourceType.audius,
      ))!.topSongs.first.isAudius,
      isTrue,
    );
    expect(calls, [
      '/v1/tracks/trending',
      '/v1/tracks/search',
      '/v1/tracks/search',
    ]);
    final videos = await repo.loadShelfTracks(
      '',
      source: MusicSourceType.youtube,
    );
    expect(videos.single.id, _seed);
    expect(calls.last, 'videos');
  });

  test(
    'shrinking the shared budget retains recently used provider data',
    () async {
      var chartCalls = 0;
      var lyricCalls = 0;
      var relatedCalls = 0;
      final repo = _repository(
        youtube: (_) async {
          chartCalls++;
          return _items([_video(_seed)]);
        },
        audius: (request) async {
          if (request.url.path == '/v1/tracks/A/related') relatedCalls++;
          return _audius();
        },
        lyrics: (_) async {
          lyricCalls++;
          return _json({'plainLyrics': 'A line'});
        },
      );
      final track = (await repo.loadShelfTracks('')).single;
      final audio = (await repo.audius.load('Artist')).first;
      await repo.fetchLyrics(track);
      expect((await repo.fetchRelatedSongs(audio)).single.id, 'B');
      // Leave the chart and related list in the last 32 entries, but evict lyrics.
      for (var i = 0; i < 30; i++) {
        await repo.audius.load('query $i');
      }
      await repo.loadShelfTracks('');
      repo.configureCache(maxEntries: 32, dataSaver: false);
      expect(repo.cacheEntries, 32);
      await repo.loadShelfTracks('');
      await repo.fetchRelatedSongs(audio);
      await repo.fetchLyrics(track);
      expect(chartCalls, 1);
      expect(lyricCalls, 2);
      expect(relatedCalls, 1);
      expect(await repo.searchSuggestions('night'), isNotEmpty);
      repo.clearCache();
      expect(repo.cacheEntries, 0);
      expect(await repo.searchSuggestions('night'), isEmpty);
      await repo.fetchRelatedSongs(audio);
      await repo.loadShelfTracks('');
      await repo.fetchLyrics(track);
      expect((chartCalls, relatedCalls, lyricCalls), (2, 2, 3));
    },
  );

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

  test('late Audius responses cannot replace a post-clear request', () async {
    final started = Completer<void>();
    final first = Completer<http.Response>();
    var calls = 0;
    final repo = _repository(
      apiKey: '',
      youtube: (_) async => fail('Unexpected YouTube call'),
      audius: (_) async {
        if (++calls == 1) {
          started.complete();
          return first.future;
        }
        return _audius();
      },
    );
    final stale = repo.loadShelfTracks(
      'artist',
      source: MusicSourceType.audius,
    );
    await started.future;
    repo.clearCache();
    final next = repo.loadShelfTracks('artist', source: MusicSourceType.audius);
    first.complete(_json({'data': []}));
    expect(await stale, isEmpty);
    expect((await next).first.id, 'A');
    expect(
      (await repo.loadShelfTracks(
        'artist',
        source: MusicSourceType.audius,
      )).first.id,
      'A',
    );
    expect(calls, 2);
  });

  test(
    'data saver requests smaller pages and covers without changing media',
    () async {
      final ytLimits = <int>[];
      final audioLimits = <int>[];
      final repo = _repository(
        youtube: (request) async {
          final params = request.url.queryParameters;
          ytLimits.add(int.parse(params['maxResults']!));
          if (ytLimits.length == 2) {
            expect(params['fields'], contains('medium/url'));
          }
          return _items([_video(_seed)]);
        },
        audius: (request) async {
          audioLimits.add(int.parse(request.url.queryParameters['limit']!));
          return _audius();
        },
      );
      final normal = (await repo.loadShelfTracks('')).single;
      final audio = (await repo.audius.load('')).first;
      repo.configureCache(maxEntries: 96, dataSaver: true);
      final saving = (await repo.loadShelfTracks('')).single;
      final audioSaving = (await repo.audius.load('')).first;
      expect(saving.art, endsWith('medium.jpg'));
      expect(normal.art, endsWith('high.jpg'));
      expect(audioSaving.art, endsWith('small.jpg'));
      expect(audio.art, endsWith('large.jpg'));
      expect(saving.source, normal.source);
      expect(audioSaving.url, audio.url);
      expect(ytLimits.last, lessThan(ytLimits.first));
      expect(audioLimits.last, lessThan(audioLimits.first));
    },
  );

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

  test('a broken Audius chart does not cancel the soundtrack shelf', () async {
    final repo = _repository(
      youtube: (_) async => fail('No cross-provider fallback'),
      audius: (request) async {
        if (request.url.path.endsWith('/trending')) return _json({}, 404);
        expect(request.url.queryParameters['query'], 'anime ost');
        return _audius();
      },
    );
    final shelves = await repo.loadExploreShelves(
      source: MusicSourceType.audius,
    );
    expect(shelves.single.kind, MusicShelfKind.soundtrack);
    expect(shelves.single.tracks.map((track) => track.title), [
      'Day A',
      'Day B',
    ]);
  });

  test('working recommendations survive a missing regional chart', () async {
    final repo = _repository(
      youtube: (_) async => fail('No cross-provider fallback'),
      audius: (request) async {
        if (request.url.path.endsWith('/trending')) return _json({}, 404);
        expect(request.url.path, '/v1/tracks/A/related');
        return _audius();
      },
    );
    final seed = MusicTrack.fromStorage({
      'id': 'A',
      'artist': 'Artist',
      'title': 'Day A',
      'path': '/artist/A',
      'seconds': 180,
    })!;
    final shelves = await repo.loadHomeShelves(
      source: MusicSourceType.audius,
      favorites: [seed],
    );
    expect(shelves.single.tracks.single.id, 'B');
  });

  test(
    'YouTube recommendations never cross providers or hide auth failures',
    () async {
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
    },
  );
}
