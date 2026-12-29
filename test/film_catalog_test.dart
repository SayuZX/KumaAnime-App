import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/ui/android/pages/film/filmCatalog.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';

CatalogPage<String> _page(List<String> ids, {bool more = false}) =>
    (items: ids, hasNextPage: more);

void main() {
  test('an older search cannot replace a new request for the same text', () async {
    final first = Completer<CatalogPage<String>>();
    var attempts = 0;
    final pages = CatalogController<String>(
      isOnline: () async => true,
      fetchPage: (page, query) async {
        if (query == 'a' && attempts++ == 0) return first.future;
        return _page([query!]);
      },
    );
    addTearDown(pages.dispose);
    final stale = pages.search('a');
    await pages.search('b');
    await pages.search(' a ');
    first.completeError(StateError('old search failed'));
    await stale;
    expect(pages.failure, isNull);
    expect(pages.items, ['a']);
  });

  test('browsing and search paginate independently and never mutate source data', () async {
    final browseMore = Completer<CatalogPage<String>>();
    final pages = CatalogController<String>(
      isOnline: () async => true,
      idOf: (id) => id,
      fetchPage: (page, query) async {
        if (query == null && page == 2) return browseMore.future;
        if (page == 1) return _page([query ?? 'one'], more: true);
        return _page(const ['found', 'extra', 'extra']);
      },
    );
    addTearDown(pages.dispose);
    await pages.reload();
    final original = pages.items;
    final more = pages.loadMore();
    await pages.search('found');
    await pages.loadMore();
    expect(pages.items, ['found', 'extra']);
    browseMore.complete(_page(const ['one', 'two', 'two']));
    await more;
    expect(pages.items, ['found', 'extra']);
    pages.clearSearch();
    expect(pages.items, ['one', 'two']);
    expect(original, ['one']);
    expect(pages.hasNextPage, isFalse);
  });

  test('loading from cache queues pagination behind the fresh first page', () async {
    final fresh = Completer<CatalogPage<String>>();
    final started = Completer<void>();
    final requested = <int>[];
    final pages = CatalogController<String>(
      isOnline: () async => true,
      idOf: (id) => id,
      fetchPage: (page, query) async {
        requested.add(page);
        if (page > 1) return _page(const ['new', 'next']);
        started.complete();
        return fresh.future;
      },
    );
    addTearDown(pages.dispose);
    final refresh = pages.reload(
      readCache: () async => _page(const ['cached'], more: true),
    );
    await started.future;
    expect(pages.items, ['cached']);
    final first = pages.loadMore();
    await pages.loadMore();
    expect(requested, [1]);
    fresh.complete(_page(const ['new'], more: true));
    await Future.wait([refresh, first]);
    expect(requested, [1, 2]);
    expect(pages.items, ['new', 'next']);
  });

  test('offline cache remains visible until a manual refresh without cache', () async {
    final pages = CatalogController<String>(
      isOnline: () async => false,
      fetchPage: (page, query) => fail('offline requests must not reach providers'),
    );
    addTearDown(pages.dispose);
    await pages.reload(readCache: () async => _page(const ['cached']));
    expect(pages.items, ['cached']);
    expect(pages.offline, isFalse);
    await pages.reload();
    expect(pages.items, isEmpty);
    expect(pages.offline, isTrue);
  });

  test('failed prefetch is shared with an open picker and can be retried', () async {
    final first = Completer<List<String>>();
    var attempts = 0;
    final choices = CatalogOptions<String>(() async {
      if (attempts++ == 0) return first.future;
      return ['Comedy'];
    });
    choices.load().ignore();
    final opening = choices.load();
    first.completeError(StateError('unavailable'));
    await expectLater(opening, throwsStateError);
    expect(await choices.load(), ['Comedy']);
    expect(await choices.load(), ['Comedy']);
    expect(attempts, 2);
  });

  test('spotlight excludes missing artwork and keeps remaining source order', () {
    final films = [
      for (var i = 0; i < 10; i++)
        Lk21Film(
          filmId: '$i',
          title: 'Title $i',
          poster: i == 0 || i == 3 ? '  ' : 'poster',
        ),
    ];
    final highlights = FilmHighlights(films);
    expect(highlights.hero.map((e) => e.filmId), ['1', '2', '4', '5', '6']);
    expect(highlights.rest.map((e) => e.filmId), ['0', '3', '7', '8', '9']);
    final sparse = FilmHighlights(films.sublist(0, 2));
    expect(sparse.hero, isEmpty);
    expect(sparse.rest.map((e) => e.filmId), ['0', '1']);
  });
}
