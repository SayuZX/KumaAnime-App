import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/features/music/controllers/music_discovery.dart';

import 'music_fixtures.dart';

class _SearchRepository extends FixtureRepository {
  final requests =
      <
        ({
          String query,
          MusicSearchFilter filter,
          String? token,
          Future<void>? aborted,
          Completer<MusicSearchResult> result,
        })
      >[];

  @override
  Future<List<MusicTrack>> loadShelfTracks(
    String query, {
    bool refresh = false,
  }) async => soundtracks();

  @override
  Future<MusicSearchResult> searchAll(
    String query, {
    MusicSearchFilter filter = MusicSearchFilter.all,
    bool refresh = false,
    String? pageToken,
    Future<void>? abortTrigger,
  }) {
    final result = Completer<MusicSearchResult>();
    requests.add((
      query: query,
      filter: filter,
      token: pageToken,
      aborted: abortTrigger,
      result: result,
    ));
    return result.future;
  }
}

void main() {
  late _SearchRepository repository;
  late MusicDiscoveryController discovery;
  final committed = <String>[];
  setUp(() {
    committed.clear();
    repository = _SearchRepository();
    discovery = MusicDiscoveryController(
      repository,
      onSearch: (result) => committed.add(result.query),
    );
  });
  tearDown(() {
    discovery.dispose();
    repository.dispose();
  });

  testWidgets(
    'typing coalesces requests and submit bypasses debounce without double charging',
    (tester) async {
      discovery.edit('ko');
      await tester.pump(const Duration(milliseconds: 240));
      discovery.edit('koplo');
      await tester.pump(const Duration(milliseconds: 240));
      expect(repository.requests, isEmpty);
      discovery.select(MusicSection.search, ' koplo ');
      final request = repository.requests.single;
      final explicit = testVideo('manual00001', title: 'Koplo Remix');
      request.result.complete(
        MusicSearchResult(query: request.query, songs: [explicit]),
      );
      await tester.pump(const Duration(milliseconds: 350));
      expect(repository.requests, hasLength(1));
      expect((await discovery.value.richSearch!).songs.single, explicit);
      expect(committed, ['koplo']);
    },
  );

  testWidgets(
    'new input aborts immediately; stale searches cannot train preferences or replace the current page',
    (tester) async {
      discovery.select(MusicSection.search, 'first');
      final stale = repository.requests.single;
      var aborted = false;
      stale.aborted!.then((_) => aborted = true);
      discovery.edit('second');
      await tester.pump();
      expect(aborted, isTrue);
      await tester.pump(const Duration(milliseconds: 310));
      final active = repository.requests.last;
      active.result.complete(const MusicSearchResult(query: 'second'));
      stale.result.complete(const MusicSearchResult(query: 'first'));
      await tester.pump();
      expect((await discovery.value.richSearch!).query, 'second');
      expect(committed, ['second']);
      discovery.edit('third');
      discovery.select(MusicSection.history, '');
      await tester.pump(const Duration(milliseconds: 500));
      expect(discovery.value.shelf, MusicSection.history);
      expect(repository.requests, hasLength(2));
    },
  );

  test('pagination keeps the first page on failure and deduplicates repeated pages and tokens', () async {
    final tracks = soundtracks();
    discovery.select(
      MusicSection.search,
      'studio',
      filter: MusicSearchFilter.songs,
    );
    repository.requests.single.result.complete(
      MusicSearchResult(
        query: 'studio',
        songs: [tracks.first],
        nextPageToken: 'two',
      ),
    );
    final first = await discovery.value.richSearch!;
    final loading = discovery.loadMore();
    await discovery.loadMore();
    expect(repository.requests, hasLength(2));
    expect(repository.requests.last.filter, MusicSearchFilter.songs);
    expect(repository.requests.last.token, 'two');
    repository.requests.last.result.completeError(TimeoutException('offline'));
    await loading;
    expect(discovery.value.pageError, isA<TimeoutException>());
    expect(await discovery.value.richSearch!, same(first));
    final retry = discovery.loadMore();
    repository.requests.last.result.complete(
      MusicSearchResult(query: 'studio', songs: tracks, nextPageToken: 'two'),
    );
    await retry;
    final merged = await discovery.value.richSearch!;
    expect(merged.allTracks, tracks);
    expect(merged.nextPageToken, isNull);
    expect(discovery.value.pageError, isNull);
    expect(committed, ['studio']);
  });

  test(
    'late playlist pages do not leak into another query or filter',
    () async {
      discovery.select(
        MusicSection.search,
        'studio',
        filter: MusicSearchFilter.playlists,
      );
      repository.requests.single.result.complete(
        const MusicSearchResult(query: 'studio', nextPageToken: 'more'),
      );
      await discovery.value.richSearch!;
      final page = discovery.loadMore();
      final stale = repository.requests.last;
      discovery.select(
        MusicSection.search,
        'studio',
        filter: MusicSearchFilter.artists,
      );
      await stale.aborted!;
      repository.requests.last.result.complete(
        const MusicSearchResult(
          query: 'studio',
          artists: [MusicArtist(id: 'A', name: 'Artist')],
        ),
      );
      stale.result.complete(
        const MusicSearchResult(
          query: 'studio',
          playlists: [MusicAlbum(id: 'P', title: 'Playlist', artist: 'Artist')],
        ),
      );
      await page;
      final current = await discovery.value.richSearch!;
      expect(current.artists.single.name, 'Artist');
      expect(current.playlists, isEmpty);
      expect(discovery.value.loadingMore, isFalse);
    },
  );
}
