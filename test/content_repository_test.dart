import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/features/content/content.dart';

http.Response _response(ContentData result) => http.Response.bytes(
  utf8.encode(
    jsonEncode({
      'result': {'result': result, 'ttlSeconds': 120},
    }),
  ),
  200,
);

void main() {
  test(
    'a refresh wins against an older in-flight lookup and requests coalesce',
    () async {
      final first = Completer<http.Response>();
      var calls = 0;
      const id = 'tvmaze:1';
      http.Response show(String title) =>
          _response({'id': id, 'kind': 'series', 'title': title});
      final repo = ContentRepository(
        client: MockClient((request) async {
          calls++;
          final payload = jsonDecode(request.body) as Map;
          return payload['refresh'] == true ? show('暁') : first.future;
        }),
      );
      addTearDown(repo.close);
      final a = repo.detail(id), b = repo.detail(id);
      expect((await repo.detail(id, refresh: true)).title, '暁');
      first.complete(show('Dawn'));
      expect((await a).title, 'Dawn');
      expect((await b).title, 'Dawn');
      expect((await repo.detail(id)).title, '暁');
      expect(calls, 2);
    },
  );

  test('season, page and search filters are independent; resolved grants are never reused', () async {
    var grants = 0;
    final repo = ContentRepository(
      client: MockClient((request) async {
        final input = jsonDecode(request.body) as Map;
        final season = input['season'] ?? 1;
        if (input['action'] == 'resolve')
          return _response({
            'id': 'film',
            'sources': [
              {'url': 'https://example.org/${++grants}', 'height': 480},
            ],
          });
        if (input['action'] == 'units')
          return _response({
            'items': [
              {'id': '$season', 'number': 1, 'season': season},
            ],
            'more': false,
          });
        final filters = input['filters'] as Map;
        return _response({
          'items': [
            {
              'id': 'film:${filters['year']}/${input['page']}',
              'title': 'Film',
              'kind': 'movie',
            },
          ],
          'unavailable': ['second'],
          'more': input['page'] == 1,
        });
      }),
    );
    addTearDown(repo.close);
    for (final season in [1, 2, 1]) {
      expect(
        (await repo.units('tvmaze:1', season: season)).items.single.season,
        season,
      );
    }
    for (final (year, page) in [(2026, 1), (2026, 2), (2024, 2)]) {
      final result = await repo.search(filters: {'year': year}, page: page);
      expect(result.items.single.id, 'film:$year/$page');
      expect(result.more, page == 1);
      expect(result.unavailable, ['second']);
    }
    for (final i in [1, 2]) {
      final unit = await repo.resolve('commonsfilm:29678708', 'film');
      expect(unit.sources.single.url, 'https://example.org/$i');
      expect(unit.sources.single.downloadable, isFalse);
    }
  });

  test('rating filters exclude unknown ratings and still work on older catalogs', () async {
    final repository = ContentRepository(client: MockClient((request) async {
      final filters = (jsonDecode(request.body) as Map)['filters'];
      expect(filters, {'country': 'KR'});
      return _response({'items': [
        {'kind': 'series', 'id': 'catalog:1', 'rating': 7.4},
        {'kind': 'series', 'id': 'catalog:2', 'rating': 7.5},
        {'kind': 'series', 'id': 'catalog:3'},
      ]});
    }));
    addTearDown(repository.close);
    final result = await repository.search(kind: 'series', filters: {'country': 'KR', 'minRating': 7.5});
    expect(result.items.single.id, 'catalog:2');
    await expectLater(repository.search(filters: {'minRating': 11}), throwsA(isA<ContentFailure>()));
  });

  test('Indonesian editions search by language across comic types, not publication country', () async {
    final repository = ContentRepository(client: MockClient((request) async {
      final input = jsonDecode(request.body) as Map;
      expect(input['kind'], 'all');
      expect(input['filters'], {'playable': true, 'language': 'id'});
      return _response({'items': [
        for (final kind in ['manga', 'comic', 'manhwa', 'manhua', 'series'])
          {'kind': kind, 'id': 'index:$kind', 'playable': true, 'languageCode': 'id'},
      ]});
    }));
    addTearDown(repository.close);
    final result = await repository.search(kind: 'indonesian');
    expect(result.items.map((e) => e.kind.name), ['manga', 'comic', 'manhwa', 'manhua']);
  });

  test('provider throttle, invalid envelope and server outage are recoverable and not cached', () async {
    final queue = [
      http.Response('', 429),
      http.Response('{', 200),
      http.Response('', 503),
      _response({'items': []}),
    ];
    final repo = ContentRepository(
      client: MockClient((_) async => queue.removeAt(0)),
    );
    addTearDown(repo.close);
    for (final code in ['resource-exhausted', 'internal', 'unavailable']) {
      await expectLater(
        repo.search(),
        throwsA(isA<ContentFailure>().having((e) => e.code, 'code', code)),
      );
    }
    expect((await repo.search()).items, isEmpty);
  });
}
