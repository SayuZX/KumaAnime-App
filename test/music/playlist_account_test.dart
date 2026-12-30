import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/features/music/services/music_playlist_service.dart';

import 'music_fixtures.dart';

class _Grant implements PlaylistAuthorization {
  _Grant(this.email);
  @override
  final String email;
  final _invalidation = StreamController<void>.broadcast(sync: true);
  final prompts = <bool>[];
  final rejected = <String>[];
  bool revoked = false;

  @override
  Stream<void> get invalidated => _invalidation.stream;

  @override
  Future<String> token({required bool interactive}) async {
    prompts.add(interactive);
    if (revoked) {
      throw const YouTubeApiException(
        YouTubeApiErrorKind.authenticationRequired,
      );
    }
    return rejected.isEmpty ? 'fixture-first' : 'fixture-renewed';
  }

  @override
  Future<void> clear(String rejectedToken) async => rejected.add(rejectedToken);
}

http.Response _items(List<Object> items) =>
    http.Response(jsonEncode({'items': items}), 200);

Map<String, Object> _album(String id) => {
  'id': id,
  'snippet': {'title': 'Private $id', 'channelTitle': 'Owner'},
  'status': {'privacyStatus': 'private'},
  'contentDetails': {'itemCount': 1},
};

void main() {
  late MusicPlaylistService session;
  late FixtureRepository repository;
  late _Grant grant;
  late Future<http.Response> Function(http.Request) respond;
  late List<http.Request> requests;

  setUp(() {
    requests = [];
    grant = _Grant('listener@example.invalid');
    repository = FixtureRepository(
      dataApi: YouTubeDataApiClient(
        apiKey: 'test_key',
        client: MockClient((request) async {
          requests.add(request);
          return respond(request);
        }),
      ),
    );
    session = MusicPlaylistService(repository, authorize: () async => grant);
  });

  tearDown(() async {
    session.dispose();
    await grant._invalidation.close();
    repository.dispose();
  });

  test('no implicit auth or requests; an invalidated account cannot populate a new session', () async {
    final started = Completer<void>();
    final delayed = Completer<http.Response>();
    await session.refresh();
    await session.open('PLFirst');
    expect(requests, isEmpty);
    expect(grant.prompts, isEmpty);
    respond = (request) async {
      if (requests.length == 1) {
        started.complete();
        return delayed.future;
      }
      return _items([_album('PLSecond')]);
    };
    await session.selectAccount();
    await session.refresh();
    expect(requests, isEmpty);
    expect(grant.prompts, isEmpty);
    final previous = session.connect();
    await started.future;
    grant._invalidation.add(null);
    expect(session.account, isNull);
    await grant._invalidation.close();
    grant = _Grant('another@example.invalid');
    await session.selectAccount();
    await session.connect();
    delayed.complete(_items([_album('PLFirst')]));
    await previous;
    expect(session.account, 'another@example.invalid');
    expect(session.albums.single.title, 'Private PLSecond');
    expect(repository.cacheEntries, 0);
    session.unlink();
    expect(session.account, isNull);
    expect(session.albums, isEmpty);
    expect(session.detail, isNull);
  });

  test('only a rejected token is refreshed; revoked consent clears all private data', () async {
    respond = (request) async {
      expect(request.url.queryParameters['mine'], 'true');
      if (requests.length == 1) {
        return http.Response(
          '{"error":{"code":401,"errors":[{"reason":"authError"}]}}',
          401,
        );
      }
      return _items([_album('PLTest')]);
    };
    await session.selectAccount();
    await session.connect();
    expect(grant.prompts, [true, false]);
    expect(grant.rejected, ['fixture-first']);
    expect(requests.last.headers['authorization'], 'Bearer fixture-renewed');
    expect(session.albums.single.id, 'PLTest');
    grant.revoked = true;
    await session.refresh();
    expect(grant.prompts, [true, false, false]);
    expect(requests, hasLength(2));
    expect(session.account, isNull);
    expect(session.albums, isEmpty);
    expect(session.error, isA<YouTubeApiException>());
  });

  test('a refreshed private collection cannot leak a cached title or playlist link into saved tracks', () async {
    respond = (request) async {
      switch (request.url.pathSegments.last) {
        case 'playlists':
          return _items([_album('PLPrivate')]);
        case 'playlistItems':
          return _items([
            {
              'id': 'first',
              'snippet': {'position': 0},
              'contentDetails': {'videoId': 'soundtrackA'},
              'status': {'privacyStatus': 'public'},
            },
          ]);
        case 'videos':
          return _items([
            {
              'id': 'soundtrackA',
              'snippet': {
                'title': 'Public title',
                'channelTitle': 'Studio',
                'categoryId': '10',
              },
              'contentDetails': {'duration': 'PT3M'},
              'status': {'privacyStatus': 'public', 'embeddable': true},
            },
          ]);
        default:
          fail('Unexpected API resource');
      }
    };
    await session.selectAccount();
    await session.connect();
    await session.open('PLPrivate');
    final track = session.detail!.tracks.single;
    expect(track.albumId, isNull);
    expect(track.albumTitle, isNull);
    expect(jsonEncode(track.toMap()), isNot(contains('PLPrivate')));
    final delayed = Completer<http.Response>();
    final started = Completer<void>();
    respond = (request) async {
      started.complete();
      return delayed.future;
    };
    final refresh = session.refresh();
    expect(session.detail, isNull);
    await started.future;
    session.unlink();
    delayed.complete(_items([]));
    await refresh;
    expect(session.detail, isNull);
    expect(session.albums, isEmpty);
    expect(session.error, isNull);
    expect(await repository.searchSuggestions('Private'), isEmpty);
  });
}
