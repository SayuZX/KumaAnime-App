import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/tracking/collection.dart';

ContentItem title(String id, String genre, {String kind = 'anime'}) =>
    ContentItem.fromMap({
      'id': 'catalog:$id',
      'kind': kind,
      'title': id,
      'genres': [genre],
      'episodeCount': 3,
      'chapterCount': 3,
      'year': 2020,
      'sources': [
        {'url': 'file:///private/video.mp4'},
      ],
      'units': [
        {
          'id': 'one',
          'pages': ['file:///private/page.jpg'],
        },
      ],
    });

ContentData page(String unit, int position, {bool complete = false}) => {
  'unitId': unit,
  'position': position,
  'total': 12,
  'complete': complete,
};

void main() {
  final seed = title('Seed', 'Mystery');
  final a = title('A', 'Sport');
  final b = title('B', 'Mystery');
  final book = title('Book', 'Drama', kind: 'manhwa');

  test('bookmarks stay private and merge offline removals independently per page', () {
    final library = TrackingCollection();
    final disk = <String, dynamic>{};
    void mark(int page, bool marked, int at) {
      disk.addAll(library.change('bookmark', {
        'unitId': 'one', 'page': page, 'marked': marked,
      }, at, item: book, queue: true));
    }
    mark(2, true, 1);
    mark(8, true, 2);
    mark(2, false, 3);
    disk.addAll(library.change('enabled', false, 4, queue: true));
    final restored = TrackingCollection()
      ..restore(disk.values.whereType<String>(), 0);
    expect(restored.library, isEmpty);
    expect(restored.history, isEmpty);
    expect(restored.batch(), isEmpty);
    restored.merge({'after': 0, 'rows': []}, []);
    final legacy = restored.batch();
    expect(legacy.single['key'], 'enabled');
    restored.merge({'after': 1, 'rows': []}, legacy);
    expect(restored.canSend, isFalse);
    expect(restored.pending, isTrue);
    restored.merge({'extendedProgress': true, 'after': 2, 'rows': [
      <String, dynamic>{
        'type': 'unit', 'id': book.id, 'unitId': 'one',
        'marks': <String, dynamic>{'2': 1, '5': 10}, 'marksAt': 10,
      },
    ]}, []);
    expect(restored.unit(book.id, 'one')!['marks'], {'2': -3, '5': 10, '8': 2});
    final batch = restored.batch();
    expect(batch.map((row) => row['at']), [2, 3]);
    restored.change('bookmark', {
      'unitId': 'one', 'page': 5, 'marked': false,
    }, 5, item: book, queue: true);
    restored.merge({'extendedProgress': true, 'after': 3, 'rows': [
      <String, dynamic>{
        'type': 'unit', 'id': book.id, 'unitId': 'one',
        'marks': <String, dynamic>{'2': -3, '5': 10, '8': 2}, 'marksAt': 10,
      },
    ]}, batch);
    expect(restored.batch().single['at'], 11);
    restored.change('progress', page('one', 4), 12, item: book, queue: false);
    expect(restored.unit(book.id, 'one')!['marks'], {'2': -3, '5': -11, '8': 2});
  });

  for (final modern in [true, false]) {
    test('queued strip and drama progress survive a ${modern ? 'modern' : 'page-only'} sync', () {
      final drama = ContentItem.fromMap({
        ...title('Series', 'Drama', kind: 'series').data,
        'collections': ['short-drama', 'asian-drama'],
        'license': 'Metadata',
      });
      final library = TrackingCollection();
      library.change('enabled', true, 1, queue: false);
      library.change('progress', {
        ...page('one', 5),
        'fraction': 723451,
      }, 2, item: book, queue: true);
      library.change('progress', page('episode', 2), 3, item: drama, queue: true);
      expect(library.batch(), isEmpty);
      library.merge({
        if (modern) 'extendedProgress': true,
        'after': 0,
        'rows': [],
      }, []);
      final sent = library.batch();
      final wire = library.payload(sent);
      expect(wire.first['value']['position'], 5);
      expect(wire.first['value']['fraction'], modern ? 723451 : null);
      expect(wire.last['item']['collections'], modern ? ['asian-drama'] : null);
      expect(jsonEncode(wire), isNot(contains('private/')));
      expect(jsonEncode(wire), isNot(contains('license')));
      expect(sent.first['value']['fraction'], 723451);
      library.merge({
        if (modern) 'extendedProgress': true,
        'after': 2,
        'rows': [
          <String, dynamic>{
            ...library.items[drama.id]!,
            'item': wire.last['item'],
          },
          <String, dynamic>{
            'type': 'unit',
            'id': book.id,
            'at': 2,
            ...(wire.first['value'] as ContentData),
          },
        ],
      }, sent);
      expect(library.pending, isFalse);
      final resumed = library.continuing.firstWhere((i) => i.id == drama.id);
      expect(resumed.strings('collections'), ['asian-drama']);
      library.change('favorite', true, 4,
        item: title('Series', 'Drama', kind: 'series'), queue: false);
      final updated = library.continuing.firstWhere((i) => i.id == drama.id);
      expect(updated.strings('collections'), ['asian-drama']);
      expect(library.unit(book.id, 'one')!['position'], 5);
    });
  }

  test('private favorites and activity influence ranking only with permission; reset leaves the collection intact', () {
    final library = TrackingCollection();
    library.change('favorite', true, 1, item: seed, queue: false);
    library.change('rating', 9, 2, item: seed, queue: false);
    expect(library.rank([a, b]), [a, b]);
    library.change('personalized', true, 3, queue: false);
    expect(library.rank([a, b]), [b, a]);
    library.change('rejected', true, 4, item: b, queue: false);
    library.change('hidden', true, 5, item: book, queue: false);
    expect(library.rank([a, b, book]), [a]);
    library.change('genres', ['Mystery'], 6, queue: false);
    library.change('reset', true, 7, queue: false);
    expect(library.genres, isEmpty);
    expect(library.rank([a, b, book]), [a, b]);
    expect(library.favorite(seed.id), isTrue);
    expect(library.rating(seed.id), 9);
  });

  test('offline restart retains independent unit positions without persisting page URLs or source grants', () {
    final library = TrackingCollection();
    final disk = <String, dynamic>{};
    disk.addAll(library.change('enabled', true, 1, queue: true));
    disk.addAll(
      library.change(
        'progress',
        page('one', 12, complete: true),
        2,
        item: book,
        queue: true,
      ),
    );
    disk.addAll(
      library.change(
        'progress',
        page('chapter/2', 12),
        3,
        item: book,
        queue: true,
      ),
    );
    disk.addAll(
      library.change(
        'progress',
        page('chapter/2', 7),
        4,
        item: book,
        queue: true,
      ),
    );
    expect(jsonEncode(disk), isNot(contains('private/')));
    final restored = TrackingCollection()
      ..restore(disk.values.whereType<String>(), 0);
    expect(restored.lastUnit(book.id), 'chapter/2');
    expect(restored.unit(book.id, 'one')?['complete'], true);
    expect(restored.unit(book.id, 'chapter/2')?['position'], 7);
    expect(restored.unit(book.id, 'chapter/2')?['complete'], false);
    expect(restored.continuing.single.id, book.id);
    expect(restored.batch().map((change) => change['at']), [1, 2, 4]);
    expect(TrackingCollection().unit(book.id, 'one'), isNull);
  });

  test(
    'an in-flight sync cannot discard a newer seek or a concurrent favorite',
    () {
      final library = TrackingCollection();
      library.change('enabled', true, 1, queue: false);
      library.change('progress', page('one', 5), 2, item: book, queue: true);
      final sent = library.batch();
      library.change(
        'progress',
        page('one', 12, complete: true),
        3,
        item: book,
        queue: true,
      );
      library.change('favorite', true, 4, item: book, queue: true);
      library.merge({
        'after': 2,
        'rows': [
          <String, dynamic>{
            'type': 'item',
            'item': librarySnapshot(book),
            'id': book.id,
            'last': 'one',
            'finished': 0,
            'metaAt': 2,
            'times': <String, dynamic>{'last': 2},
          },
          <String, dynamic>{
            'type': 'unit',
            'id': book.id,
            'at': 2,
            ...page('one', 5),
          },
        ],
      }, sent);
      expect(library.unit(book.id, 'one')?['position'], 12);
      expect(library.favorite(book.id), isTrue);
      expect(library.items[book.id]?['finished'], 1);
      expect(library.batch().map((change) => change['at']), [3, 4]);
    },
  );

  test('Library edits after a profile sync supersede remote timestamps even on a slower clock', () {
    final library = TrackingCollection();
    library.merge({
      'after': 10,
      'rows': [
        <String, dynamic>{
          'type': 'item',
          'id': book.id,
          'item': librarySnapshot(book),
          'status': 'paused',
          'favorite': true,
          'listed': true,
          'times': <String, dynamic>{
            'status': 210,
            'favorite': 211,
            'listed': 210,
          },
          'updatedAt': 10,
        },
      ],
    }, []);
    library.change('favorite', false, 150, item: book, queue: true);
    library.change('status', 'reading', 151, item: book, queue: true);
    expect(library.favorite(book.id), isFalse);
    expect(library.status(book.id), 'reading');
    expect(library.batch().map((change) => change['at']), [212, 213]);
  });

  test('revoking history drops queued automatic activity but preserves explicit follows', () {
    final library = TrackingCollection();
    library.change('enabled', true, 1, queue: true);
    library.change('viewed', true, 2, item: seed, queue: true);
    library.change('progress', page('one', 2), 3, item: seed, queue: true);
    library.change('following', true, 4, item: seed, queue: true);
    library.change('enabled', false, 5, queue: true);
    expect(library.batch().map((change) => change['key']), [
      'following',
      'enabled',
    ]);
    expect(library.continuing, isEmpty);
    expect(library.recent, isEmpty);
    expect(library.unit(seed.id, 'one')?['position'], 2);
  });

  test('completion at the bottom of a long last page differs from entering that page', () {
    final library = TrackingCollection();
    library.change('enabled', true, 1, queue: false);
    library.change('progress', page('one', 12), 2, item: book, queue: false);
    expect(library.unit(book.id, 'one')?['complete'], isFalse);
    library.change(
      'progress',
      page('one', 12, complete: true),
      3,
      item: book,
      queue: false,
    );
    expect(library.unit(book.id, 'one')?['complete'], isTrue);
    library.change(
      'status',
      ReadStatus.completed.name,
      4,
      item: book,
      queue: false,
    );
    expect(library.continuing, isEmpty);
    expect(library.listed(book.id), isTrue);
  });
}
