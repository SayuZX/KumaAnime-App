import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/content/browse/catalog.dart';
import 'package:kumaanime/features/content/browse/detail_loader.dart';
import 'package:kumaanime/features/content/browse/search.dart';
import 'package:kumaanime/features/content/browse/units.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';

ContentItem _item(String id, String title, {ContentData fields = const {}}) =>
    ContentItem.fromMap({'id': id, 'title': title, 'kind': 'anime', ...fields});
ContentUnit _unit(
  String id,
  int number, {
  int season = 1,
  bool playable = true,
}) => ContentUnit.fromMap({
  'id': id,
  'number': number,
  'season': season,
  'playable': playable,
});

class _Pages extends ContentRepository {
  final requests = <String, Completer<ContentPage>>{};
  final cancelled = <String>{};
  final detailReads = <String>[];
  final seasons = <int?>[];
  @override
  Future<ContentItem> detail(
    String id, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async {
    detailReads.add(id);
    if (id == 'a:1') throw const ContentFailure('unavailable');
    if (id == 'a:2') throw const ContentFailure('permission-denied');
    if (id == 'a:3') throw const ContentFailure('not-found');
    return _item(id, 'Other');
  }

  @override
  Future<ContentPage> search({
    String query = '',
    String kind = 'all',
    String sort = 'popular',
    int page = 1,
    ContentData filters = const {},
    Future<void>? abortTrigger,
    bool refresh = false,
  }) {
    final key = '$query/$page';
    unawaited(
      abortTrigger?.then((_) {
        cancelled.add(key);
      }),
    );
    return (requests[key] = Completer<ContentPage>()).future;
  }

  @override
  Future<ContentUnits> units(
    String id, {
    int page = 1,
    int? season,
    Future<void>? abortTrigger,
  }) async {
    seasons.add(season);
    return ContentUnits(
      items: [
        for (var i = page == 1 ? 1 : 100; i <= (page == 1 ? 100 : 200); i++)
          _unit('$i', i),
      ],
      more: page == 1,
    );
  }
}

void main() {
  test('temporary failures use alternate metadata while denials and removals stop immediately', () async {
    final api = _Pages();
    addTearDown(api.close);
    final cancellation = Completer<void>().future;
    const alternatives = [
      {'id': 'a:1'},
      {'id': 'b:1'},
    ];
    final item = await fetchDetail(
      api,
      'a:1',
      alternatives,
      cancellation: cancellation,
    );
    expect(item.id, 'b:1');
    expect(api.detailReads, ['a:1', 'b:1']);
    for (final id in ['a:2', 'a:3']) {
      api.detailReads.clear();
      await expectLater(
        fetchDetail(api, id, alternatives, cancellation: cancellation),
        throwsA(isA<ContentFailure>()),
      );
      expect(api.detailReads, [id]);
    }
  });
  test('fractional chapters sort numerically and date-only releases do not imply a specific time', () {
    final extra = ContentUnit.fromMap({
      'id': 'bonus',
      'number': 11.5,
      'release': '2026-12-31',
    });
    final ordered = selectUnits([
      _unit('twelve', 12),
      extra,
      _unit('eleven', 11),
    ]);
    expect(ordered.map((unit) => unit.id), ['eleven', 'bonus', 'twelve']);
    expect(selectUnits(ordered, search: '11.5'), [extra]);
    expect(dayOnly(extra), isTrue);
    expect(
      dayOnly(ContentUnit.fromMap({'release': '2026-12-31T04:00:00Z'})),
      isFalse,
    );
  });
  test('suggestions rank exact aliases, Japanese titles and single transpositions without mixing people', () {
    final index = SuggestionIndex()
      ..add([
        _item(
          'a:1',
          'Arcadia',
          fields: {
            'originalTitle': 'アルカディア',
            'aliases': ['The Garden'],
            'cast': ['Kento Takahashi'],
          },
        ),
        _item('a:2', 'Arcadia II'),
      ]);
    expect(index.suggest('アルカ', ''), ['アルカディア']);
    expect(index.suggest('garde', ''), ['The Garden']);
    expect(index.suggest('Arcaida', ''), ['Arcadia']);
    expect(index.suggest('Kento', ''), isEmpty);
    expect(index.suggest('Kento', 'actor'), ['Kento Takahashi']);
  });
  test(
    'query year and person filters do not mutate or mask explicit choices',
    () {
      final filters = <String, dynamic>{
        'genres': ['Action', 'Fantasy'],
      };
      final input = searchInput('  Garden 2017  ', '', filters);
      expect(input.query, 'Garden');
      expect(input.filters['year'], 2017);
      expect(filters.containsKey('year'), isFalse);
      expect(searchInput('1984', '', {'year': 2020}).query, '1984');
      expect(
        searchInput('Studio 2000', 'studio', filters).filters['studio'],
        'Studio 2000',
      );
      expect(recentSearches(['GARDEN', 'Rose'], ' garden '), [
        'garden',
        'Rose',
      ]);
    },
  );
  test(
    'discard superseded responses, keep page order and collapse repeated IDs',
    () async {
      final api = _Pages();
      addTearDown(api.close);
      final catalog = CatalogSearch(
        api,
        kind: 'all',
        sort: 'popular',
        filters: const {},
      );
      addTearDown(catalog.dispose);
      final old = catalog.reset('old');
      final latest = catalog.reset('latest');
      final one = _item('a:1', 'One');
      api.requests['latest/1']!.complete(ContentPage(items: [one], more: true));
      await latest;
      api.requests['old/1']!.complete(
        ContentPage(items: [_item('a:3', 'Old')], more: false),
      );
      await old;
      expect(api.cancelled, contains('old/1'));
      final next = catalog.load();
      api.requests['latest/2']!.complete(
        ContentPage(items: [one, _item('a:2', 'Two')], more: false),
      );
      await next;
      expect(catalog.items.map((e) => e.title), ['One', 'Two']);
      expect(catalog.more, isFalse);
    },
  );
  test('matching external ids keep source choices and do not merge remakes with conflicting ids', () async {
    final api = _Pages();
    addTearDown(api.close);
    final search = CatalogSearch(
      api,
      kind: 'all',
      sort: 'popular',
      filters: const {},
    );
    addTearDown(search.dispose);
    ContentItem row(String id, String imdb) => _item(
      id,
      'Title',
      fields: {
        'externalIds': {'imdb': imdb, 'tvdb': 113},
        'providers': [
          {'id': id},
        ],
      },
    );
    final first = search.reset('Title');
    api.requests['Title/1']!.complete(
      ContentPage(items: [row('a:1', 'A')], more: true),
    );
    await first;
    final second = search.load();
    api.requests['Title/2']!.complete(
      ContentPage(items: [row('b:2', 'A'), row('b:3', 'B')], more: false),
    );
    await second;
    expect(search.items.map((i) => i.id), ['a:1', 'b:3']);
    expect(search.items.first.rows('providers').map((p) => p['id']), [
      'a:1',
      'b:2',
    ]);
  });
  test(
    'a late keyword preload cannot overwrite a refreshed trending page',
    () async {
      final api = _Pages();
      addTearDown(api.close);
      final search = CatalogSearch(
        api,
        kind: 'all',
        sort: 'trending',
        filters: const {},
      );
      addTearDown(search.dispose);
      final pending = search.keywords();
      final preload = api.requests['/1']!;
      final fresh = search.reset('', refresh: true);
      api.requests['/1']!.complete(
        ContentPage(items: [_item('a:2', 'New')], more: false),
      );
      await fresh;
      preload.complete(ContentPage(items: [_item('a:1', 'Old')], more: false));
      await pending;
      expect(search.trending, ['New']);
      expect(search.index.suggest('Old', ''), isEmpty);
    },
  );

  test(
    'a reused external ID cannot conflate different release years across pages',
    () async {
      final api = _Pages();
      addTearDown(api.close);
      final search = CatalogSearch(
        api,
        kind: 'anime',
        sort: 'popular',
        filters: const {},
      );
      addTearDown(search.dispose);
      for (final page in [1, 2]) {
        final loaded = page == 1 ? search.reset('Dawn') : search.load();
        api.requests['Dawn/$page']!.complete(
          ContentPage(
            items: [
              _item(
                'a:$page',
                'Dawn',
                fields: {
                  'year': 2010 + page,
                  'externalIds': {'db': 7},
                },
              ),
            ],
            more: page == 1,
          ),
        );
        await loaded;
      }
      expect(search.items.map((e) => e.year), [2011, 2012]);
    },
  );

  test(
    'local season filters do not change the server cursor for later chapters',
    () async {
      final api = _Pages();
      addTearDown(api.close);
      final catalog = UnitCatalog(
        _item(
          'a:1',
          'Dawn',
          fields: {
            'kind': 'comic',
            'chapterCount': 200,
            'units': [_unit('1', 1).data, _unit('2', 2, season: 2).data],
          },
        ),
        api,
      );
      addTearDown(catalog.dispose);
      catalog.change(selected: 2);
      await catalog.load();
      catalog.change();
      await catalog.load();
      expect(api.seasons, [null, null]);
      expect(catalog.all.last.number, 200);
    },
  );

  test('chapter search and descending view preserve all pages in API order for reader', () async {
    final api = _Pages();
    addTearDown(api.close);
    final catalog = UnitCatalog(
      _item('a:1', 'A', fields: {'kind': 'manga', 'chapterCount': 200}),
      api,
    );
    addTearDown(catalog.dispose);
    await catalog.load();
    catalog.change(term: '187');
    expect(catalog.visible, isEmpty);
    await catalog.load();
    expect(catalog.visible.single.number, 187);
    catalog.change(term: '');
    catalog.change(reverse: true);
    expect(catalog.visible.first.number, 200);
    expect(catalog.all.map((e) => e.number), List.generate(200, (i) => i + 1));
    expect(catalog.nextPage, isNull);
  });
  test('next episode skips a blocked unit and follows season order, not display order', () {
    final movie = _item('a:1', 'A', fields: {'playable': true});
    final rows = selectUnits([
      _unit('next', 1, season: 2),
      _unit('blocked', 5, playable: false),
      _unit('seen', 4),
    ]);
    expect(resumeUnit(movie, rows, 'seen', (id) => id == 'seen')?.id, 'next');
    expect(selectUnits(rows, season: 1, descending: true).map((e) => e.id), [
      'blocked',
      'seen',
    ]);
    expect(
      playableUnit(
        movie,
        ContentUnit.fromMap({'id': 'preview', 'resolvable': false}),
      ),
      isFalse,
    );
  });
  test(
    'party invitations are room-bound even if the snapshot lacks noForward',
    () {
      const message = ChatMessage(
        id: 'm',
        senderId: 'alice',
        text: 'Join',
        extras: {
          'subtype': 'share',
          'share': {'source': 'novaParty'},
        },
      );
      expect(canForwardMessage(message, 'alice'), isFalse);
    },
  );
  test('shared catalog references never enter the legacy film or article URL routes', () {
    NChatShareData share(String id, String source) => NChatShareData(
      kind: NChatShareKind.article,
      title: 'A',
      refId: id,
      source: source,
    );
    final uri = shareUri(share('manga:42', 'novaContent'))!;
    expect(uri.host, 'catalog');
    expect(uri.queryParameters['id'], 'manga:42');
    expect(shareUri(share('https://example.com', 'novaParty')), isNull);
    expect(shareUri(share('https://example.com', 'novaContent')), isNull);
    expect(shareUri(share('bad reference', 'novaContent')), isNull);
    expect(safeMediaUri(uri.toString(), link: true), isNull);
  });
}
