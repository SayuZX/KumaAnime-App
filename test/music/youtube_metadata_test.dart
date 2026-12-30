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
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/features/music/services/music_metadata_cache.dart';

const _first = 'one_track01';
const _second = 'two_track02';
const _channel = 'UCartist';

http.Response _json(Object body, [int status = 200]) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), status);

http.Response _items(List<Object?> items, {String? next}) =>
    _json({'items': items, if (next != null) 'nextPageToken': next});

Map<String, Object> _video(
  String id, {
  String title = '夜 &amp; 星',
  String channel = 'Artist - Topic',
  String duration = 'PT3M4S',
  String category = '10',
  bool embeddable = true,
  String live = 'none',
}) => {
  'id': id,
  'snippet': {
    'title': title,
    'categoryId': category,
    'channelId': _channel,
    'channelTitle': channel,
    'liveBroadcastContent': live,
    'thumbnails': {
      'maxres': {'url': 'http://example.org/insecure.jpg'},
      'high': {'url': 'https://i.ytimg.com/vi/$id/hqdefault.jpg'},
    },
  },
  'contentDetails': {'duration': duration},
  'status': {'embeddable': embeddable, 'privacyStatus': 'public'},
};

Map<String, Object> _playlistItem(String id) => {
  'contentDetails': {'videoId': id},
};

YouTubeDataApiClient _api(Future<http.Response> Function(http.Request) handle) {
  final client = YouTubeDataApiClient(
    client: MockClient((request) async {
      expectSync(request.url.origin, 'https://youtube.googleapis.com');
      expectSync(request.url.queryParameters, isNot(contains('key')));
      expectSync(request.headers['x-goog-api-key'], 'test-only');
      return handle(request);
    }),
    apiKey: 'test-only',
  );
  addTearDown(client.dispose);
  return client;
}

Matcher _fails(YouTubeApiErrorKind kind) =>
    throwsA(isA<YouTubeApiException>().having((e) => e.kind, 'kind', kind));

void main() {
  for (final detail in [true, false]) {
    test(
      'disconnecting stops ${detail ? 'playlist items' : 'account lists'} before the next page',
      () async {
        final abort = Completer<void>();
        final started = Completer<void>();
        final response = Completer<http.Response>();
        final endpoints = <String>[];
        final api = YouTubeDataApiClient(
          apiKey: '',
          client: MockClient((request) async {
            final endpoint = request.url.pathSegments.last;
            endpoints.add(endpoint);
            if (detail && endpoint == 'playlists') {
              return _items([
                {
                  'id': 'PLmine',
                  'snippet': {'title': 'Private'},
                },
              ]);
            }
            started.complete();
            return response.future;
          }),
        );
        addTearDown(api.dispose);
        final cancelled = expectLater(
          detail
              ? api.accountPlaylist(
                  'PLmine',
                  'synthetic',
                  abortTrigger: abort.future,
                )
              : api.accountPlaylists('synthetic', abortTrigger: abort.future),
          throwsA(isA<http.RequestAbortedException>()),
        );
        await started.future;
        abort.complete();
        await cancelled;
        response.complete(_items([], next: 'next'));
        await Future<void>.delayed(Duration.zero);
        expect(endpoints, ['playlists', if (detail) 'playlistItems']);
      },
    );
  }
  test('home interleaves public channel collections and only fetches playlist tracks on demand', () async {
    var requests = 0;
    final api = _api((request) async {
      expect(request.url.pathSegments.last, 'playlists');
      final channel = request.url.queryParameters['channelId']!;
      requests++;
      return _items([
        for (final id in ['PL$channel', 'PLsame', 'PLempty', 'PLprivate'])
          {
            'id': id,
            'snippet': {'title': id, 'channelTitle': channel},
            'contentDetails': {'itemCount': id == 'PLempty' ? 0 : 4},
            'status': {
              'privacyStatus': id == 'PLprivate' ? 'private' : 'public',
            },
          },
      ]);
    });
    final repo = MusicRepository(dataApi: api);
    addTearDown(repo.dispose);
    final seeds = [
      for (final channel in ['UCA', 'UCB'])
        MusicTrack.youtube(
          videoId: channel == 'UCA' ? _first : _second,
          title: 'Song',
          artist: channel,
          artistId: channel,
        )!,
    ];
    final lists = await repo.featuredCollections(seeds);
    expect(lists.map((a) => a.id), ['PLUCA', 'PLUCB', 'PLsame']);
    expect(requests, 2);
    await repo.featuredCollections(seeds);
    expect(requests, 2);
    repo.configureCache(maxEntries: 96, dataSaver: true);
    expect((await repo.featuredCollections(seeds)).map((a) => a.id), [
      'PLUCA',
      'PLsame',
    ]);
    expect(requests, 3);
  });

  test('an inaccessible channel cannot hide other public playlists', () async {
    final api = _api((request) async {
      final channel = request.url.queryParameters['channelId'];
      if (channel == 'UCprivate') {
        return _json({
          'error': {'status': 'PERMISSION_DENIED'},
        }, 403);
      }
      return _items([
        {
          'id': 'PLmix',
          'snippet': {'title': 'Open skies', 'channelTitle': 'More'},
          'contentDetails': {'itemCount': 4},
          'status': {'privacyStatus': 'public'},
        },
      ]);
    });
    final repo = MusicRepository(dataApi: api);
    addTearDown(repo.dispose);
    final seeds = [
      for (final channel in ['UCprivate', 'UCmore'])
        MusicTrack.youtube(
          videoId: channel == 'UCprivate' ? _first : _second,
          artistId: channel,
          title: 'Song',
          artist: channel,
        )!,
    ];
    final lists = await repo.featuredCollections(seeds);
    expect(lists.single.title, 'Open skies');
    await expectLater(
      repo.featuredCollections([seeds.first]),
      _fails(YouTubeApiErrorKind.accessDenied),
    );
  });

  for (final broken in ['ID', 'JP']) {
    test('Explore keeps the other chart when $broken is malformed', () async {
      final api = _api((request) async {
        final region = request.url.queryParameters['regionCode'];
        return region == broken
            ? _json({'items': null})
            : _items([_video(_first)]);
      });
      final repo = MusicRepository(dataApi: api);
      addTearDown(repo.dispose);
      final shelf = (await repo.loadExploreShelves()).single;
      expect(shelf.tracks.single.id, _first);
      expect(
        shelf.kind,
        broken == 'ID' ? MusicShelfKind.japan : MusicShelfKind.indonesia,
      );
    });
  }

  test('a failed refresh retains the unexpired chart, not the error', () async {
    var calls = 0;
    final api = _api((request) async {
      calls++;
      if (calls == 2) return _json({'items': 'not a list'});
      return _items([_video(calls == 1 ? _first : _second)]);
    });
    expect((await api.fetchTrendingMusic()).single.id, _first);
    await expectLater(
      api.fetchTrendingMusic(refresh: true),
      _fails(YouTubeApiErrorKind.invalidResponse),
    );
    expect((await api.fetchTrendingMusic()).single.id, _first);
    expect(calls, 2);
    expect((await api.fetchTrendingMusic(refresh: true)).single.id, _second);
  });

  test('chart coalesces requests, rejects unavailable items and preserves true metadata', () async {
    var calls = 0;
    final api = _api((request) async {
      calls++;
      final params = request.url.queryParameters;
      expect(params['chart'], 'mostPopular');
      expect(params['videoCategoryId'], '10');
      expect(params['regionCode'], 'ID');
      return _items([
        null,
        _video(_first),
        _video(_first),
        _video('not_play001', embeddable: false),
        _video('live_item01', live: 'live'),
        _video('not_song001', category: '17'),
        _video('not_valid01', duration: 'PT0S'),
        _video('bad'),
        _video(_second, duration: 'P1DT2H4M5S'),
      ]);
    });
    final batches = await Future.wait([
      api.fetchTrendingMusic(),
      api.fetchTrendingMusic(),
    ]);
    final tracks = batches.first;
    expect(tracks.map((t) => t.id), [_first, _second]);
    expect(tracks.first.title, '夜 & 星');
    expect(tracks.first.artist, 'Artist');
    expect(tracks.first.artistId, _channel);
    expect(tracks.first.seconds, 184);
    expect(tracks.last.seconds, 93845);
    expect(tracks.first.art, 'https://i.ytimg.com/vi/$_first/hqdefault.jpg');
    await api.fetchTrendingMusic();
    expect(calls, 1);
    await api.fetchTrendingMusic(refresh: true);
    expect(calls, 2);
  });

  test('a region without a dedicated chart uses only music from the combined chart', () async {
    final api = _api((request) async {
      final params = request.url.queryParameters;
      if (params.containsKey('videoCategoryId')) {
        return _json({
          'error': {
            'errors': [
              {'reason': 'videoChartNotFound'},
            ],
          },
        }, 400);
      }
      expect(params['regionCode'], 'JP');
      return _items([_video(_first, category: '20'), _video(_second)]);
    });
    expect((await api.fetchTrendingMusic(regionCode: 'jp')).single.id, _second);
  });

  test(
    'an empty category chart uses the music entries of the regional chart',
    () async {
      final api = _api((request) async {
        if (request.url.queryParameters.containsKey('videoCategoryId')) {
          return _items([]);
        }
        return _items([_video(_first, category: '24'), _video(_second)]);
      });
      expect((await api.fetchTrendingMusic()).single.id, _second);
    },
  );

  test(
    'mixed results preserve order across videos and songs in the queue',
    () async {
      final api = _api((request) async {
        if (request.url.path.endsWith('/search')) {
          return _items([
            for (final id in [_second, _first])
              {
                'id': {'videoId': id},
              },
          ]);
        }
        return _items([
          _video(_first),
          _video(_second, title: 'Night (Official Video)', channel: 'Artist'),
        ]);
      });
      final result = await api.search('Night');
      expect(result.songs.single.id, _first);
      expect(result.videos.single.id, _second);
      expect(result.allTracks.map((t) => t.id), [_second, _first]);
    },
  );

  test(
    'non-music hits trigger one cached music search without losing artists',
    () async {
      var searches = 0;
      final api = _api((request) async {
        final params = request.url.queryParameters;
        if (request.url.path.endsWith('/search')) {
          searches++;
          if (params['videoCategoryId'] == '10') {
            return _items([
              {
                'id': {'videoId': _second},
              },
            ]);
          }
          return _items([
            {
              'id': {'videoId': _first},
            },
            {
              'id': {'channelId': _channel},
              'snippet': {'title': 'Artist'},
            },
          ]);
        }
        return _items([
          params['id'] == _first
              ? _video(_first, category: '24')
              : _video(_second),
        ]);
      });
      final result = await api.search('Night');
      expect(result.artists.single.id, _channel);
      expect(result.allTracks.single.id, _second);
      expect((await api.searchMusic('Night')).single.id, _second);
      expect(searches, 2);
    },
  );

  test('mixed search follows relevance order and local suggestions do not issue requests', () async {
    var calls = 0;
    final api = _api((request) async {
      calls++;
      final params = request.url.queryParameters;
      if (request.url.path.endsWith('/search')) {
        expect(params['q'], 'Night & Day');
        expect(params['type'], 'video,channel,playlist');
        expect(params, isNot(contains('videoCategoryId')));
        return _items([
          for (final id in [_second, _first, _second])
            {
              'id': {'videoId': id},
            },
          {
            'id': {'channelId': _channel},
            'snippet': {'title': 'Artist - Topic'},
          },
          {
            'id': {'playlistId': 'OLAK5uy_one'},
            'snippet': {'title': 'Record'},
          },
          {
            'id': {'playlistId': 'PLmix'},
            'snippet': {'title': 'Night &#39;Mix&#39;'},
          },
        ]);
      }
      expect(params['id'], '$_second,$_first');
      return _items([_video(_first), _video(_second, title: 'Nightfall')]);
    });
    final repo = MusicRepository(dataApi: api);
    addTearDown(repo.dispose);
    final result = await repo.searchAll('  Night  & Day  ');
    expect(result.songs.map((t) => t.id), [_second, _first]);
    expect(result.artists.single.name, 'Artist');
    expect(result.albums.single.isPlaylist, isFalse);
    expect(result.playlists.single.title, "Night 'Mix'");
    expect(
      await repo.searchSuggestions('night'),
      containsAll(['Nightfall', 'Night & Day']),
    );
    await repo.searchAll('night & day');
    expect(calls, 2);
  });

  test(
    'filtered search drains cached matches before requesting the next page',
    () async {
      const third = 'three_song3';
      final pages = <String?>[];
      final api = _api((request) async {
        final params = request.url.queryParameters;
        if (request.url.path.endsWith('/search')) {
          expect(params['fields'], contains('nextPageToken'));
          expect(params['type'], 'video');
          expect(params['videoSyndicated'], 'true');
          pages.add(params['pageToken']);
          final more = params['pageToken'] == 'next+token=';
          return _items([
            for (final id in more ? [third] : [_first, _second])
              {
                'id': {'videoId': id},
              },
          ], next: more ? null : 'next+token=');
        }
        expect(params, isNot(contains('maxResults')));
        expect(params, isNot(contains('pageToken')));
        expect(params, isNot(contains('regionCode')));
        return _items([
          for (final id in params['id']!.split(',').reversed) _video(id),
        ]);
      });
      Future<MusicSearchResult> page([String? token]) => api.search(
        'Band',
        filter: MusicSearchFilter.songs,
        maxResults: 1,
        pageToken: token,
      );
      final first = await page();
      final second = await page(first.nextPageToken);
      expect(first.songs.single.id, _first);
      expect(second.songs.single.id, _second);
      expect(pages, [null]);
      final last = await page(second.nextPageToken);
      expect(last.songs.single.id, third);
      expect(last.nextPageToken, isNull);
      expect(pages, [null, 'next+token=']);
      expect((api.quota.searches, api.quota.reads), (2, 2));
    },
  );

  test(
    'cancelling one subscriber does not abort a shared remote search',
    () async {
      final abort = Completer<void>();
      final started = Completer<void>();
      final finish = Completer<http.Response>();
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos'))
          return _items([_video(_first)]);
        started.complete();
        return finish.future;
      });
      final cancelled = expectLater(
        api.search('Night', abortTrigger: abort.future),
        throwsA(isA<http.RequestAbortedException>()),
      );
      await started.future;
      final active = api.search('night');
      abort.complete();
      await cancelled;
      finish.complete(
        _items([
          {
            'id': {'videoId': _first},
          },
        ]),
      );
      expect((await active).songs.single.id, _first);
      expect(api.quota.searches, 1);
    },
  );

  test(
    'an abandoned search cannot hydrate, cache, or replace a new request',
    () async {
      final abort = Completer<void>();
      final started = Completer<void>();
      final finish = Completer<http.Response>();
      var requests = 0;
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos')) {
          expect(request.url.queryParameters['id'], _second);
          return _items([_video(_second)]);
        }
        if (++requests == 1) {
          started.complete();
          return finish.future;
        }
        return _items([
          {
            'id': {'videoId': _second},
          },
        ]);
      });
      final cancelled = expectLater(
        api.search('Night', abortTrigger: abort.future),
        throwsA(isA<http.RequestAbortedException>()),
      );
      await started.future;
      abort.complete();
      await cancelled;
      final active = api.search('Night');
      finish.complete(
        _items([
          {
            'id': {'videoId': _first},
          },
        ]),
      );
      expect((await active).songs.single.id, _second);
      expect((await api.search('Night')).songs.single.id, _second);
      expect((api.quota.searches, api.quota.reads), (2, 1));
    },
  );

  testWidgets('cancellation during transient backoff stops the retry', (
    tester,
  ) async {
    final abort = Completer<void>();
    final api = _api((_) async => _json({}, 503));
    final cancelled = expectLater(
      api.search('Night', abortTrigger: abort.future),
      throwsA(isA<http.RequestAbortedException>()),
    );
    await tester.pump();
    expect(api.quota.searches, 1);
    abort.complete();
    await tester.pump();
    await cancelled;
    await tester.pump(const Duration(seconds: 1));
    expect(api.quota.searches, 1);
  });

  test(
    'a linked video reports regional restrictions; a discovery batch skips it',
    () async {
      final api = _api(
        (_) async => _items([
          {
            ..._video(_first),
            'contentDetails': {
              'duration': 'PT3M',
              'regionRestriction': {
                'allowed': ['JP'],
              },
            },
          },
        ]),
      );
      expect(await api.fetchVideosByIds([_first]), isEmpty);
      await expectLater(
        api.search('https://youtu.be/$_first'),
        _fails(YouTubeApiErrorKind.regionalRestriction),
      );
      expect(api.quota.reads, 1);
      expect(api.quota.searches, 0);
    },
  );

  test('release hints, language, publication and child-directed status survive hydration', () async {
    final api = _api((request) async {
      final fields = request.url.queryParameters['fields']!;
      for (final field in [
        'description',
        'defaultAudioLanguage',
        'defaultLanguage',
        'madeForKids',
        'publishedAt',
      ]) {
        expect(fields, contains(field));
      }
      return _items([
        for (final id in [_first, _second])
          {
            ..._video(id),
            'snippet': {
              'title': 'Ocean (Official Audio)',
              'channelTitle': 'Studio',
              'categoryId': '10',
              'description': 'New release',
              'defaultLanguage': 'en',
              if (id == _first) 'defaultAudioLanguage': 'id',
              'publishedAt': '2026-05-21T00:00:00Z',
            },
            'status': {
              'privacyStatus': 'public',
              'embeddable': true,
              'madeForKids': id == _first,
            },
            'contentDetails': {
              'duration': 'PT3M',
              'licensedContent': id == _first,
            },
          },
      ]);
    });
    final tracks = await api.fetchVideosByIds([_first, _second]);
    expect(tracks.first.language, 'id');
    expect(tracks.last.language, 'en');
    expect(tracks.first.publishedAt, DateTime.utc(2026, 5, 21));
    expect(tracks.first.description, 'New release');
    expect(tracks.first.madeForKids, isTrue);
    expect(tracks.first.official, isTrue);
    expect(tracks.last.official, isFalse);
    expect(tracks.last.madeForKids, isFalse);
  });

  test('switching video filters shares search quota and only returns the requested section', () async {
    var calls = 0;
    final api = _api((request) async {
      calls++;
      final params = request.url.queryParameters;
      if (request.url.path.endsWith('/search')) {
        expect(params['type'], 'video');
        expect(params['videoCategoryId'], '10');
        expect(params['videoEmbeddable'], 'true');
        return _items([
          for (final id in [_first, _second])
            {
              'id': {'videoId': id},
            },
        ]);
      }
      return _items([
        _video(_first),
        _video(
          _second,
          title: 'Night (Official Music Video)',
          channel: 'Artist',
        ),
      ]);
    });
    expect((await api.searchMusic('Night')).map((t) => t.id), [
      _first,
      _second,
    ]);
    final songs = await api.search('Night', filter: MusicSearchFilter.songs);
    expect(songs.songs.single.id, _first);
    expect(songs.videos, isEmpty);
    final video = await api.search('Night', filter: MusicSearchFilter.videos);
    expect(video.videos.single.isVideo, isTrue);
    expect(video.videos.single.id, _second);
    expect(video.songs, isEmpty);
    expect(calls, 2);
  });

  test('channel and playlist filters do not request videos or leak unrelated types', () async {
    final api = _api((request) async {
      final params = request.url.queryParameters;
      expect(request.url.path, '/youtube/v3/search');
      expect(params, isNot(contains('videoCategoryId')));
      if (params['type'] == 'channel') {
        return _items([
          {
            'id': {'channelId': _channel},
            'snippet': {'title': 'Artist'},
          },
        ]);
      }
      expect(params['type'], 'playlist');
      return _items([
        {
          'id': {'playlistId': 'PLlist'},
          'snippet': {'title': 'Mix'},
        },
        {
          'id': {'playlistId': 'OLAK5uy_one'},
          'snippet': {'title': 'Record'},
        },
      ]);
    });
    final artist = await api.search(
      'Artist',
      filter: MusicSearchFilter.artists,
    );
    expect(artist.artists.single.id, _channel);
    final album = await api.search('Record', filter: MusicSearchFilter.albums);
    expect(album.albums.single.id, 'OLAK5uy_one');
    expect(album.playlists, isEmpty);
    final list = await api.search('Mix', filter: MusicSearchFilter.playlists);
    expect(list.playlists.map((a) => a.id), contains('PLlist'));
    expect(list.albums, isEmpty);
  });

  test(
    'request preview loads only selected metadata and retains the provider',
    () async {
      var calls = 0;
      final api = _api((request) async {
        calls++;
        expect(request.url.queryParameters['id'], _first);
        return _items([
          {
            'id': _first,
            'snippet': {
              'description': '  Studio recording  ',
              'publishedAt': '2023-03-15T12:30:00Z',
            },
            'topicDetails': {
              'topicCategories': [
                'https://en.wikipedia.org/wiki/Music',
                'https://en.wikipedia.org/wiki/Pop_music',
              ],
            },
          },
        ]);
      });
      final repo = MusicRepository(dataApi: api);
      addTearDown(repo.dispose);
      final song = MusicTrack.youtube(
        videoId: _first,
        title: 'Song',
        artist: 'Singer',
      )!;
      final details = await repo.fetchRequestMetadata(song);
      expect(details.releaseYear, 2023);
      expect(details.description, 'Studio recording');
      expect(details.genre, 'Pop music');
      await repo.fetchRequestMetadata(song);
      expect(calls, 1);
    },
  );

  test(
    'a failed follow-up lookup does not discard a matched playlist',
    () async {
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos')) {
          return _json({
            'error': {
              'details': [
                {'reason': 'API_KEY_SERVICE_BLOCKED'},
              ],
            },
          }, 403);
        }
        return _items([
          {
            'id': {'videoId': _first},
          },
          {
            'id': {'playlistId': 'PLsky'},
            'snippet': {'title': 'Sky'},
          },
        ]);
      });
      final result = await api.search('Sky');
      expect(result.playlists.single.title, 'Sky');
      expect(result.allTracks, isEmpty);
    },
  );

  test(
    'mixed search keeps collections when video hydration hits quota',
    () async {
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos')) {
          return _json({
            'error': {
              'errors': [
                {'reason': 'quotaExceeded'},
              ],
            },
          }, 403);
        }
        expect(request.url.queryParameters['type'], 'video,channel,playlist');
        return _items([
          {
            'id': {'videoId': _first},
          },
          {
            'id': {'playlistId': 'PLmix'},
            'snippet': {'title': 'Mix'},
          },
        ]);
      });
      final result = await api.search('Mix');
      expect(result.playlists.single.id, 'PLmix');
      expect(result.allTracks, isEmpty);
    },
  );

  test('share links resolve directly without leaking share parameters or spending search quota', () async {
    var headers = 0;
    final api = _api((request) async {
      final params = request.url.queryParameters;
      expect(request.url.toString(), isNot(contains('share-token')));
      switch (request.url.pathSegments.last) {
        case 'playlists':
          headers++;
          expect(params['id'], 'OLAK5uy_one');
          return _items([
            {
              'id': 'OLAK5uy_one',
              'snippet': {
                'title': 'A Record',
                'channelTitle': 'The Band - Topic',
                'publishedAt': '2022-03-01T00:00:00Z',
              },
            },
          ]);
        case 'playlistItems':
          return _items([_playlistItem(_first)]);
        case 'videos':
          expect(params['id'], _first);
          return _items([_video(_first)]);
        default:
          fail('A share link already names the resource');
      }
    });
    final repo = MusicRepository(dataApi: api);
    addTearDown(repo.dispose);
    final track = await repo.searchAll(
      'https://youtu.be/$_first?si=share-token',
    );
    expect(track.songs.single.id, _first);
    final short = await repo.searchAll('youtu.be/$_first/?si=share-token');
    expect(short.songs.single.id, _first);
    final unrelated = await repo.searchAll(
      'https://example.org/?si=share-token',
    );
    expect(unrelated.isEmpty, isTrue);
    final result = await repo.searchAll(
      'https://music.youtube.com/browse/VLOLAK5uy_one?si=share-token',
    );
    expect(result.albums.single.subtitle, 'The Band · 2022');
    expect(await repo.searchSuggestions('share-token'), isEmpty);
    expect(await repo.searchSuggestions('record   a'), ['A Record']);
    final album = await repo.fetchAlbumOrPlaylist(result.albums.single.id);
    expect(album!.tracks.single.albumId, 'OLAK5uy_one');
    expect(headers, 1);
  });

  test(
    'section limits apply after region, availability and music filtering',
    () async {
      final ids = List.generate(8, (i) => i.toString().padLeft(11, '0'));
      var searches = 0;
      final api = _api((request) async {
        if (request.url.path.endsWith('/search')) {
          searches++;
          return _items([
            for (final id in ids)
              {
                'id': {'videoId': id},
              },
          ]);
        }
        return _items([
          _video(ids[7]),
          _video(ids[6], title: 'Bintang (Explicit)'),
          _video(ids[5], title: 'Bintang (Video Klip)', channel: 'Band'),
          {
            ..._video(ids[4]),
            'contentDetails': {
              'duration': 'PT2M',
              'contentRating': {'ytRating': 'ytAgeRestricted'},
            },
          },
          {
            ..._video(ids[3]),
            'contentDetails': {
              'duration': 'PT2M',
              'regionRestriction': {'allowed': <String>[]},
            },
          },
          {
            ..._video(ids[2]),
            'contentDetails': {
              'duration': 'PT2M',
              'regionRestriction': {
                'blocked': ['ID'],
              },
            },
          },
          {
            ..._video(ids[1]),
            'status': {'uploadStatus': 'rejected'},
          },
          _video(ids[0], category: '24'),
        ]);
      });
      final songs = await api.search(
        'Band',
        filter: MusicSearchFilter.songs,
        maxResults: 1,
      );
      expect(songs.songs.single.id, ids[6]);
      expect(songs.songs.single.explicit, isTrue);
      final videos = await api.search(
        'Band',
        filter: MusicSearchFilter.videos,
        maxResults: 2,
      );
      expect(videos.videos.single.id, ids[5]);
      expect(searches, 1);
    },
  );

  test(
    'exhausted music fallback preserves mixed search artist results',
    () async {
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos')) return _items([]);
        if (request.url.queryParameters['type'] == 'video') {
          return _json({
            'error': {
              'errors': [
                {'reason': 'quotaExceeded'},
              ],
            },
          }, 403);
        }
        return _items([
          {
            'id': {'videoId': _first},
          },
          {
            'id': {'channelId': _channel},
            'snippet': {'title': 'Artist'},
          },
        ]);
      });
      final result = await api.search('Artist');
      expect(result.artists.single.id, _channel);
      expect(result.allTracks, isEmpty);
      await expectLater(
        api.searchMusic('Artist'),
        _fails(YouTubeApiErrorKind.quotaExceeded),
      );
    },
  );

  test('playlist links accept only validated YouTube playlist IDs', () {
    for (final url in [
      'https://music.youtube.com/playlist?list=PL_id-12&si=ignored',
      'https://www.youtube.com/watch?v=$_second&list=PL_id-12',
      'm.youtube.com/browse/VLPL_id-12/',
      'https://youtu.be/$_first?list=PL_id-12',
    ]) {
      expect(YouTubeDataApiClient.playlistId(url), 'PL_id-12');
    }
    for (final url in [
      'https://youtube.com.other.org/playlist?list=PLprivate',
      'https://user@youtube.com/playlist?list=PLprivate',
      'youtube.com/playlist?list=bad%0Aid',
      'youtube.com/playlist?list=../invalid',
      'youtube.com/playlist?list=',
      'PL_id-12',
    ]) {
      expect(YouTubeDataApiClient.playlistId(url), isNull);
    }
  });

  test('account playlist pages and video lookups do not leak into public cache, headers or other accounts', () async {
    final cache = MusicMetadataCache();
    final api = YouTubeDataApiClient(
      apiKey: 'public-test',
      client: MockClient((request) async {
        final auth = request.headers['authorization'];
        final params = request.url.queryParameters;
        expect(request.url.origin, 'https://youtube.googleapis.com');
        expect(request.url.toString(), isNot(contains('synthetic-')));
        expect(request.followRedirects, isFalse);
        if (auth == null) {
          expect(request.headers['x-goog-api-key'], 'public-test');
          if (request.url.path.endsWith('/playlists')) return _items([]);
          expect(params['id'], _first);
          return _items([_video(_first, title: 'Public')]);
        }
        expect(request.headers['x-goog-api-key'], isNull);
        final owner = switch (auth) {
          'Bearer synthetic-one' => 'First',
          'Bearer synthetic-two' => 'Second',
          _ => fail('Unexpected identity'),
        };
        switch (request.url.pathSegments.last) {
          case 'playlists':
            expect(params['part'], contains('contentDetails'));
            expect(params['fields'], contains('itemCount'));
            final mine = params['mine'] == 'true';
            if (mine) {
              expect(params['id'], isNull);
              expect(params['channelId'], isNull);
            } else {
              expect(params['id'], 'PLprivate');
            }
            final more = params['pageToken'] == 'next-page';
            return _items([
              {
                'id': more ? 'PLmore' : 'PLprivate',
                'snippet': {'title': '$owner album', 'channelTitle': owner},
                'status': {'privacyStatus': 'private'},
                'contentDetails': {'itemCount': more ? 0 : 3},
              },
            ], next: mine && !more ? 'next-page' : null);
          case 'playlistItems':
            expect(params['playlistId'], 'PLprivate');
            return _items([
              _playlistItem(_first),
              _playlistItem(_second),
              {
                ..._playlistItem('private_001'),
                'status': {'privacyStatus': 'private'},
              },
            ]);
          case 'videos':
            expect(params['id'], '$_first,$_second');
            return _items([
              _video(_first, title: 'Public song'),
              {
                ..._video(_second),
                'status': {'privacyStatus': 'unlisted', 'embeddable': true},
              },
            ]);
          default:
            fail('Unexpected account endpoint');
        }
      }),
    )..useMetadataCache(cache);
    addTearDown(api.dispose);
    final lists = await Future.wait([
      api.accountPlaylists('synthetic-one'),
      api.accountPlaylists('synthetic-two'),
    ]);
    expect(lists.first.map((album) => album.id), ['PLprivate', 'PLmore']);
    expect(lists.first.first.artist, 'First');
    expect(lists.first.first.trackCount, 3);
    expect(lists.last.first.artist, 'Second');
    for (final (token, name) in [
      ('synthetic-one', 'First'),
      ('synthetic-two', 'Second'),
    ]) {
      final album = await api.accountPlaylist('PLprivate', token);
      expect(album!.title, '$name album');
      expect(album.tracks.single.id, _first);
      expect(album.tracks.single.albumId, isNull);
      expect(album.tracks.single.albumTitle, isNull);
    }
    expect(cache.length, 0);
    expect(await api.fetchPlaylist('PLprivate'), isNull);
    expect((await api.fetchVideosByIds([_first])).single.title, 'Public');
    expect(
      (await api.accountPlaylist('PLprivate', 'synthetic-one'))!.artist,
      'First',
    );
  });

  test('OAuth-only reads reject missing or insufficient grants without retrying or exposing a token', () async {
    var calls = 0;
    final api = YouTubeDataApiClient(
      apiKey: '',
      client: MockClient((request) async {
        calls++;
        expect(request.headers['x-goog-api-key'], isNull);
        expect(request.headers['authorization'], 'Bearer synthetic');
        return _json({
          'error': {
            'message': 'private title and synthetic token',
            'errors': [
              {'reason': 'insufficientPermissions'},
            ],
          },
        }, 403);
      }),
    );
    addTearDown(api.dispose);
    for (final token in ['', 'bad\r\nvalue', 'synthetic']) {
      await expectLater(
        api.accountPlaylists(token),
        throwsA(
          isA<YouTubeApiException>()
              .having(
                (e) => e.kind,
                'kind',
                YouTubeApiErrorKind.authenticationRequired,
              )
              .having(
                (e) => e.toString(),
                'safe description',
                isNot(contains('synthetic')),
              ),
        ),
      );
    }
    expect(calls, 1);
  });

  test(
    'refresh replaces the playlist header, tracks and video metadata together',
    () async {
      var revision = 1;
      final api = _api(
        (request) async => switch (request.url.pathSegments.last) {
          'playlists' => _items([
            {
              'id': 'PLlist',
              'snippet': {'title': 'List $revision'},
              'contentDetails': {'itemCount': 2},
            },
          ]),
          'playlistItems' => _items([
            {'id': 'a', ..._playlistItem(_first)},
            {'id': 'b', ..._playlistItem(_first)},
          ]),
          'videos' => _items([_video(_first, title: 'Song $revision')]),
          _ => fail('Unexpected request'),
        },
      );
      expect((await api.fetchPlaylist('PLlist'))!.title, 'List 1');
      revision++;
      final fresh = await api.fetchPlaylist('PLlist', refresh: true);
      expect(fresh!.title, 'List 2');
      expect(fresh.trackCount, 2);
      expect(fresh.tracks.map((t) => t.title), ['Song 2', 'Song 2']);
      expect((await api.fetchPlaylist('PLlist'))!.title, 'List 2');
    },
  );

  test('playlist positions across pages outrank item arrival and private entries are skipped', () async {
    final api = _api((request) async {
      final params = request.url.queryParameters;
      switch (request.url.pathSegments.last) {
        case 'playlists':
          return _items([
            {
              'snippet': {'title': 'Night - EP'},
            },
          ]);
        case 'playlistItems':
          if (params['pageToken'] == null) {
            return _items([
              {
                ..._playlistItem(_second),
                'snippet': {'position': 2},
              },
              {
                ..._playlistItem('private_001'),
                'status': {'privacyStatus': 'private'},
              },
            ], next: 'next');
          }
          return _items([
            {
              ..._playlistItem(_first),
              'snippet': {'position': 0},
            },
            {
              ..._playlistItem(_second),
              'snippet': {'position': 3},
            },
          ]);
        case 'videos':
          expect(params['id'], '$_first,$_second');
          return _items([_video(_second), _video(_first)]);
        default:
          fail('Unexpected request');
      }
    });
    final album = await api.fetchPlaylist('PLrecord');
    expect(album!.tracks.map((t) => t.id), [_first, _second, _second]);
    expect(album.tracks.last.albumTitle, 'Night - EP');
  });

  test(
    'cyclic playlists fail without hydrating or caching an incomplete result',
    () async {
      var pages = 0;
      final api = _api((request) async {
        switch (request.url.pathSegments.last) {
          case 'playlists':
            return _items([
              {
                'snippet': {'title': 'Mix'},
              },
            ]);
          case 'playlistItems':
            if (++pages <= 2)
              return _items([_playlistItem(_second)], next: 'loop');
            return _items([_playlistItem(_first)]);
          case 'videos':
            expect(request.url.queryParameters['id'], _first);
            return _items([_video(_first)]);
          default:
            fail('Unexpected request');
        }
      });
      await expectLater(
        api.fetchPlaylist('PLmix'),
        _fails(YouTubeApiErrorKind.invalidResponse),
      );
      expect((await api.fetchPlaylist('PLmix'))!.tracks.single.id, _first);
    },
  );

  test('playlist page tokens and videos.list batches preserve order despite omissions', () async {
    final ids = List.generate(52, (i) => i.toString().padLeft(11, '0'));
    final batchLengths = <int>[];
    final api = _api((request) async {
      final params = request.url.queryParameters;
      switch (request.url.pathSegments.last) {
        case 'playlists':
          return _items([
            {
              'id': 'PLlist',
              'snippet': {'title': 'Selected', 'channelTitle': 'Curator'},
            },
          ]);
        case 'playlistItems':
          expect(params['playlistId'], 'PLlist');
          if (params['pageToken'] == null) {
            return _items(
              ids.take(50).map(_playlistItem).toList(),
              next: 'second',
            );
          }
          expect(params['pageToken'], 'second');
          return _items([
            _playlistItem(ids[49]),
            ...ids.skip(50).map(_playlistItem),
          ]);
        case 'videos':
          final batch = params['id']!.split(',');
          batchLengths.add(batch.length);
          return _items([
            for (final id in batch.reversed)
              if (id != ids[1]) _video(id),
          ]);
        default:
          fail('Unexpected playlist endpoint');
      }
    });
    final playlist = await api.fetchPlaylist('PLlist');
    expect(playlist!.title, 'Selected');
    expect(playlist.artist, 'Curator');
    expect(playlist.tracks.map((t) => t.id), ids.where((id) => id != ids[1]));
    expect(batchLengths, [50, 2]);
  });

  test(
    'large lookups preserve order across independently completed batches',
    () async {
      final ids = List.generate(157, (i) => i.toString().padLeft(11, '0'));
      final api = _api((request) async {
        final batch = request.url.queryParameters['id']!.split(',');
        expect(batch.length, lessThanOrEqualTo(50));
        if (batch.first == ids.first) await Future<void>.delayed(Duration.zero);
        return _items([
          for (final id in batch.reversed)
            if (id != ids[50]) _video(id),
        ]);
      });
      final tracks = await api.fetchVideosByIds([...ids, ids[1], ids[100]]);
      expect(tracks.map((track) => track.id), ids.where((id) => id != ids[50]));
    },
  );

  test('album tracks keep their parent link without contaminating later video lookups', () async {
    final api = _api(
      (request) async => switch (request.url.pathSegments.last) {
        'playlists' => _items([
          {
            'snippet': {'title': 'New Album'},
          },
        ]),
        'playlistItems' => _items([_playlistItem(_first)]),
        'videos' => _items([_video(_first)]),
        _ => fail('Unexpected endpoint'),
      },
    );
    final album = await api.fetchPlaylist('OLAK5uy_one');
    expect(album!.tracks.single.albumId, album.id);
    expect(album.tracks.single.albumTitle, album.title);
    expect((await api.fetchVideosByIds([_first])).single.albumId, isNull);
  });

  test('related and artist views share channel uploads, excluding the seed only for related', () async {
    final calls = <String>[];
    final api = _api((request) async {
      final endpoint = request.url.pathSegments.last;
      calls.add(endpoint);
      switch (endpoint) {
        case 'channelSections':
          return _items([
            {
              'contentDetails': {
                'channels': [_channel, 'UCfeatured'],
              },
            },
          ]);
        case 'channels':
          if (request.url.queryParameters['id'] == 'UCfeatured') {
            return _items([
              {
                'id': 'UCfeatured',
                'snippet': {'title': 'Another artist'},
              },
            ]);
          }
          return _items([
            {
              'snippet': {'title': 'Artist - Topic'},
              'statistics': {
                'subscriberCount': '100',
                'hiddenSubscriberCount': true,
              },
              'contentDetails': {
                'relatedPlaylists': {'uploads': 'UUuploads'},
              },
            },
          ]);
        case 'playlistItems':
          expect(request.url.queryParameters['playlistId'], 'UUuploads');
          return _items([
            _playlistItem(_first),
            _playlistItem(_second),
          ], next: 'moreUploads');
        case 'playlists':
          expect(request.url.queryParameters['channelId'], _channel);
          return _items([
            {
              'id': 'PLartist',
              'snippet': {'title': 'All singles'},
            },
          ]);
        case 'videos':
          return _items([_video(_second), _video(_first)]);
        default:
          fail('Artist discovery should not consume search quota');
      }
    });
    final repo = MusicRepository(dataApi: api);
    addTearDown(repo.dispose);
    final artist = await repo.fetchArtist(_channel);
    expect(artist!.name, 'Artist');
    expect(artist.subscribers, isNull);
    expect(artist.topSongs.map((t) => t.id), [_first, _second]);
    expect(artist.albums.single.id, 'PLartist');
    expect(
      (await repo.fetchRelatedSongs(artist.topSongs.first)).single.id,
      _second,
    );
    expect(artist.relatedArtists.single.name, 'Another artist');
    expect(
      calls,
      unorderedEquals([
        'channels',
        'playlistItems',
        'playlists',
        'videos',
        'channelSections',
        'channels',
      ]),
    );
  });

  test('artist previews skip an unavailable first page and preserve featured order in radio', () async {
    const third = 'three_song3';
    const fourth = 'four_song04';
    const fifth = 'five_song05';
    var calls = 0;
    final api = _api((request) async {
      calls++;
      final params = request.url.queryParameters;
      switch (request.url.pathSegments.last) {
        case 'channels':
          return _items([
            for (final id in params['id']!.split(',').reversed)
              {
                'id': id,
                'snippet': {'title': id},
                'contentDetails': {
                  'relatedPlaylists': {'uploads': 'UU$id'},
                },
              },
          ]);
        case 'channelSections':
          return _items([
            {
              'contentDetails': {
                'channels': [_channel, 'UCB', 'UCC', 'UCB'],
              },
            },
          ]);
        case 'playlistItems':
          if (params['playlistId'] == 'UU$_channel' &&
              params['pageToken'] == null) {
            return _items([_playlistItem(fifth)], next: 'older');
          }
          final ids = switch (params['playlistId']) {
            'UU$_channel' => [_first, _second, fifth],
            'UUUCB' => [_first, third, _second],
            'UUUCC' => [fourth, third],
            _ => fail('Unexpected playlist'),
          };
          return _items(ids.map(_playlistItem).toList());
        case 'videos':
          if (params['id'] == fifth)
            return _items([_video(fifth, live: 'upcoming')]);
          return _items([
            for (final id in params['id']!.split(',')) _video(id),
          ]);
        case 'playlists':
          return _items([]);
        default:
          fail('Radio must not spend search quota');
      }
    });
    final artist = await api.fetchArtist(_channel);
    expect(artist!.relatedArtists.map((a) => a.id), ['UCB', 'UCC']);
    expect(artist.topSongs.map((t) => t.id), [_first, _second, fifth]);
    final picks = await api.relatedUploads(_channel, _first);
    expect(picks.map((t) => t.id), [_second, third, fourth, fifth]);
    final before = calls;
    final other = await api.relatedUploads(_channel, _second);
    expect(other.map((t) => t.id), [_first, third, fourth, fifth]);
    expect(calls, before);
  });

  test(
    'artist-curated playlist augments uploads even without featured channels',
    () async {
      final api = _api((request) async {
        final params = request.url.queryParameters;
        return switch (request.url.pathSegments.last) {
          'channels' => _items([
            {
              'contentDetails': {
                'relatedPlaylists': {'uploads': 'UUmain'},
              },
            },
          ]),
          'channelSections' => _items([
            {
              'contentDetails': {
                'playlists': ['PLselected'],
              },
            },
          ]),
          'playlistItems' => _items([
            _playlistItem(params['playlistId'] == 'UUmain' ? _first : _second),
          ]),
          'videos' => _items([_video(params['id']!)]),
          _ => fail('Unexpected request'),
        };
      });
      expect((await api.relatedUploads(_channel, _first)).single.id, _second);
    },
  );

  test('personalized shelves exclude chart, seeds and previously shown recommendations', () async {
    const shared = 'three_song3';
    const chart = 'four_song04';
    const discovery = 'five_song05';
    final api = _api((request) async {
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
        case 'channelSections':
          return _items([]);
        case 'playlistItems':
          return _items([
            for (final id in [_first, _second, chart, shared])
              _playlistItem(id),
            if (params['playlistId'] == 'UUUCB') _playlistItem(discovery),
          ]);
        case 'videos':
          if (params.containsKey('chart')) return _items([_video(chart)]);
          return _items([
            for (final id in params['id']!.split(',')) _video(id),
          ]);
        default:
          fail('Recommendations should never spend search quota');
      }
    });
    final repo = MusicRepository(dataApi: api);
    addTearDown(repo.dispose);
    final shelves = await repo.loadHomeShelves(
      history: [
        MusicTrack.youtube(
          videoId: _first,
          artistId: 'UCA',
          artist: 'A',
          title: 'One',
        )!,
        MusicTrack.youtube(
          videoId: _second,
          artistId: 'UCB',
          artist: 'B',
          title: 'Two',
        )!,
      ],
    );
    expect(shelves.map((s) => s.title), ['A', 'B']);
    expect(shelves.map((s) => s.tracks.single.id), [shared, discovery]);
  });

  test(
    'radio alternates two artists, excluding queue tracks and duplicate picks',
    () {
      final tracks = [
        for (var i = 0; i < 7; i++)
          MusicTrack.youtube(
            videoId: i.toString().padLeft(11, '0'),
            title: 'Song $i',
            artist: i < 4 ? (i.isEven ? 'Band' : 'BAND') : 'Solo',
          )!,
      ];
      final radio = MusicRecommendationEngine.spreadByArtist(
        [...tracks, tracks.last],
        excludeIds: {tracks.first.id},
        seed: 1,
      );
      expect(
        radio.map((t) => t.id),
        unorderedEquals(tracks.skip(1).map((t) => t.id)),
      );
      for (var i = 1; i < radio.length; i++) {
        expect(
          radio[i].artist.toLowerCase(),
          isNot(radio[i - 1].artist.toLowerCase()),
        );
      }
    },
  );

  test('a missing featured section does not discard artist tracks', () async {
    final api = _api(
      (request) async => switch (request.url.pathSegments.last) {
        'channels' => _items([
          {
            'snippet': {'title': 'Artist'},
            'contentDetails': {
              'relatedPlaylists': {'uploads': 'UUuploads'},
            },
          },
        ]),
        'channelSections' => _json({
          'error': {'code': 404},
        }, 404),
        'playlists' => _items([]),
        'playlistItems' => _items([_playlistItem(_first)]),
        'videos' => _items([_video(_first)]),
        _ => fail('Unexpected endpoint'),
      },
    );
    final artist = await api.fetchArtist(_channel);
    expect(artist!.topSongs.single.id, _first);
    expect(artist.relatedArtists, isEmpty);
  });

  test(
    'malformed playlist pagination is not cached as a complete playlist',
    () async {
      var calls = 0;
      final api = _api(
        (request) async => switch (request.url.pathSegments.last) {
          'playlists' => _items([
            {
              'snippet': {'title': 'Mix'},
            },
          ]),
          'playlistItems' =>
            ++calls == 1
                ? _json({
                    'items': [_playlistItem(_second)],
                    'nextPageToken': 42,
                  })
                : _items([_playlistItem(_first)]),
          'videos' => _items([_video(_first)]),
          _ => fail('Unexpected endpoint'),
        },
      );
      await expectLater(
        api.fetchPlaylist('PLmix'),
        _fails(YouTubeApiErrorKind.invalidResponse),
      );
      expect((await api.fetchPlaylist('PLmix'))!.tracks.single.id, _first);
    },
  );

  test(
    'artist errors retain the provider kind across concurrent requests',
    () async {
      final api = _api((request) async {
        if (request.url.path.endsWith('/channels')) {
          return _items([
            {
              'snippet': {'title': 'Artist'},
            },
          ]);
        }
        return _json({
          'error': {
            'details': [
              {'reason': 'SERVICE_DISABLED'},
            ],
          },
        }, 403);
      });
      await expectLater(
        api.fetchArtist(_channel),
        _fails(YouTubeApiErrorKind.apiDisabled),
      );
    },
  );

  test(
    'search quota stops additional search calls, not chart lookups',
    () async {
      var searches = 0;
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos'))
          return _items([_video(_first)]);
        searches++;
        return _json({
          'error': {
            'errors': [
              {'reason': 'quotaExceeded'},
            ],
          },
        }, 403);
      });
      for (final q in ['night', 'day']) {
        await expectLater(
          api.searchMusic(q),
          _fails(YouTubeApiErrorKind.quotaExceeded),
        );
      }
      expect(searches, 1);
      expect((await api.fetchTrendingMusic()).single.id, _first);
    },
  );

  for (final midnight in [
    DateTime.utc(2026, 1, 2, 8),
    DateTime.utc(2026, 3, 9, 7),
    DateTime.utc(2026, 11, 2, 8),
  ]) {
    test(
      'server quota backoff survives cache clear and resets at $midnight',
      () async {
        var now = midnight.subtract(const Duration(minutes: 30));
        var calls = 0;
        final api = YouTubeDataApiClient(
          apiKey: 'test',
          now: () => now,
          client: MockClient((_) async {
            if (++calls > 1) return _items([_video(_first)]);
            return _json({
              'error': {
                'errors': [
                  {'reason': 'quotaExceeded'},
                ],
              },
            }, 403);
          }),
        );
        addTearDown(api.dispose);
        final cache = MusicMetadataCache();
        api.useMetadataCache(cache);
        await expectLater(
          api.fetchTrendingMusic(),
          _fails(YouTubeApiErrorKind.quotaExceeded),
        );
        cache.clear();
        now = midnight.subtract(const Duration(seconds: 1));
        await expectLater(
          api.fetchTrendingMusic(),
          _fails(YouTubeApiErrorKind.quotaExceeded),
        );
        expect(api.quota.resetsAt, midnight);
        expect(api.quota.readBlocked, isTrue);
        expect(api.quota.searchBlocked, isFalse);
        expect(calls, 1);
        now = midnight;
        expect((await api.fetchTrendingMusic()).single.id, _first);
        expect(api.quota.reads, 1);
        expect(api.quota.readBlocked, isFalse);
      },
    );
  }

  testWidgets(
    'a retryable transport error recovers without spending a second search page',
    (tester) async {
      var calls = 0;
      final api = _api((request) async {
        if (request.url.path.endsWith('/videos'))
          return _items([_video(_first)]);
        if (++calls == 1) throw http.ClientException('offline');
        return _items([
          {
            'id': {'videoId': _first},
          },
        ]);
      });
      final result = api.search('Night');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect((await result).songs.single.id, _first);
      expect((api.quota.searches, api.quota.reads), (2, 1));
    },
  );

  for (final (reason, kind) in [
    ('API_KEY_INVALID', YouTubeApiErrorKind.invalidKey),
    ('API_KEY_ANDROID_APP_BLOCKED', YouTubeApiErrorKind.restricted),
    ('API_KEY_IOS_APP_BLOCKED', YouTubeApiErrorKind.restricted),
    ('API_KEY_SERVICE_BLOCKED', YouTubeApiErrorKind.restricted),
    ('ipRefererBlocked', YouTubeApiErrorKind.restricted),
    ('forbidden', YouTubeApiErrorKind.accessDenied),
    ('dailyLimitExceeded', YouTubeApiErrorKind.quotaExceeded),
    ('SERVICE_DISABLED', YouTubeApiErrorKind.apiDisabled),
    ('accessNotConfigured', YouTubeApiErrorKind.apiDisabled),
  ]) {
    test(
      '$reason is never retried, treated as an empty result, or exposed verbatim',
      () async {
        var requests = 0;
        final api = _api((_) async {
          requests++;
          return _json({
            'error': {
              'message': 'sensitive',
              'details': [
                {'reason': reason},
              ],
            },
          }, 403);
        });
        await expectLater(
          api.searchMusic('night'),
          throwsA(
            isA<YouTubeApiException>()
                .having((e) => e.kind, 'kind', kind)
                .having(
                  (e) => e.toString(),
                  'message',
                  isNot(contains('sensitive')),
                ),
          ),
        );
        expect(requests, 1);
      },
    );
  }

  test(
    'a malformed payload does not poison the successful empty-result cache',
    () async {
      var calls = 0;
      final api = _api(
        (_) async => ++calls == 1 ? _json({'items': null}) : _items([]),
      );
      await expectLater(
        api.searchMusic('day'),
        _fails(YouTubeApiErrorKind.invalidResponse),
      );
      expect(await api.searchMusic('day'), isEmpty);
      expect(await api.searchMusic('day'), isEmpty);
      expect(calls, 2);
    },
  );

  testWidgets('transient failures back off and stop after the third attempt', (
    tester,
  ) async {
    var attempts = 0;
    final api = _api((_) async {
      attempts++;
      return http.Response('temporarily unavailable', 503);
    });
    final result = expectLater(
      api.fetchTrendingMusic(),
      _fails(YouTubeApiErrorKind.unavailable),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 249));
    expect(attempts, 1);
    await tester.pump(const Duration(milliseconds: 101));
    expect(attempts, 2);
    // The first two randomized delays sum to 750–948 ms from start.
    await tester.pump(const Duration(milliseconds: 399));
    expect(attempts, 2);
    await tester.pump(const Duration(milliseconds: 201));
    await result;
    expect(attempts, 3);
  });

  testWidgets(
    'stalled requests terminate with a timeout instead of an empty chart',
    (tester) async {
      final api = _api((_) => Completer<http.Response>().future);
      final result = expectLater(
        api.fetchTrendingMusic(),
        _fails(YouTubeApiErrorKind.timeout),
      );
      await tester.pump();
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(seconds: 5));
        await tester.pump(const Duration(seconds: 1));
      }
      await result;
    },
  );

  test('server Retry-After prevents immediate repeat requests', () async {
    var calls = 0;
    final api = _api((_) async {
      calls++;
      return http.Response('', 429, headers: {'retry-after': '120'});
    });
    await expectLater(
      api.fetchTrendingMusic(),
      _fails(YouTubeApiErrorKind.rateLimited),
    );
    await expectLater(
      api.search('Night'),
      _fails(YouTubeApiErrorKind.rateLimited),
    );
    expect(calls, 1);
  });

  test('a malformed key never leaves the client', () async {
    final api = YouTubeDataApiClient(
      apiKey: 'bad\nvalue',
      client: MockClient((_) async => fail('No invalid key in HTTP headers')),
    );
    addTearDown(api.dispose);
    await expectLater(
      api.fetchTrendingMusic(),
      _fails(YouTubeApiErrorKind.invalidKey),
    );
  });

  test('missing key never redirects home, search, explore or artist to another service', () async {
    final repo = MusicRepository(
      dataApi: YouTubeDataApiClient(
        apiKey: '',
        client: MockClient((_) async => fail('No key')),
      ),
    );
    addTearDown(repo.dispose);
    for (final request in <Future<Object?> Function()>[
      () => repo.loadShelfTracks(''),
      () => repo.loadExploreShelves(),
      () => repo.searchAll('Night'),
      () => repo.fetchArtist(_channel, fallbackName: 'Artist'),
      () => repo.fetchAlbumOrPlaylist('PLsaved'),
    ]) {
      await expectLater(request(), _fails(YouTubeApiErrorKind.notConfigured));
    }
    expect(await repo.searchSuggestions('ni'), isEmpty);
  });

  test(
    'lyrics use a single identified LRCLIB lookup and retain UTF-8 timestamps',
    () async {
      var calls = 0;
      final lyrics = LyricsService(
        client: MockClient((request) async {
          calls++;
          expect(request.url.host, 'lrclib.net');
          expect(request.url.queryParameters['track_name'], 'Night');
          expect(request.url.queryParameters['artist_name'], 'Artist');
          return _json({'syncedLyrics': '[00:10.5][01:22.03] 星'});
        }),
      );
      addTearDown(lyrics.dispose);
      final track = MusicTrack.youtube(
        videoId: _first,
        title: 'Artist - Night (Official Audio)',
        artist: 'Artist',
      )!;
      final results = await Future.wait([
        lyrics.fetchLyrics(track),
        lyrics.fetchLyrics(track),
      ]);
      expect(results.first!.syncedLines.map((l) => l.timeMs), [10500, 82030]);
      expect(results.first!.syncedLines.first.text, '星');
      expect(calls, 1);
    },
  );
}
