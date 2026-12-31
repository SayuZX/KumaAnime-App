import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/reader/controller.dart';
import 'package:kumaanime/features/content/reader/reading.dart';
import 'package:kumaanime/features/content/tracking/tracking.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _Paths extends PathProviderPlatform {
  _Paths(this.path);
  final String path;
  @override
  Future<String?> getApplicationSupportPath() async => path;
}

class _Chapters extends ContentRepository {
  ContentUnit chapter(int number) => ContentUnit.fromMap({
    'id': '$number',
    'number': number,
    'license': 'CC0',
    'pages': [
      for (var i = 1; i <= 601; i++) 'https://example.org/$number/$i.jpg',
    ],
  });

  @override
  Future<ContentUnit> resolve(
    String id,
    String unitId, {
    bool refresh = false,
    Future<void>? abortTrigger,
  }) async => chapter(int.parse(unitId));

  @override
  Future<ContentUnits> units(
    String id, {
    int page = 1,
    int? season,
    Future<void>? abortTrigger,
  }) async => ContentUnits(items: [chapter(page)], more: page < 4);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reader skips catalog-only chapters but keeps locally granted siblings', () {
    ContentUnit chapter(int n, Map<String, dynamic> extra) => ContentUnit.fromMap({
      'id': '$n', 'number': n, 'provider': 'archive', 'license': 'CC0', ...extra,
    });
    final units = [
      chapter(1, {'resolvable': true}),
      chapter(2, {'resolvable': false}),
      chapter(3, {'resolvable': true, 'drm': true}),
      chapter(4, {'resolvable': true}),
    ];
    final item = ContentItem.fromMap({
      'kind': 'manga', 'id': 'archive:book', 'provider': 'archive', 'playable': true,
    });
    final online = NovaReaderController(item: item, unit: units.first, units: units);
    addTearDown(online.dispose);
    expect(online.chapters.map((u) => u.id), ['1', '4']);
    final saved = [for (final n in [1, 4]) chapter(n, {'downloadable': true})];
    final offline = NovaReaderController(
      item: ContentItem.fromMap({'kind': 'manga', 'id': item.id, 'provider': 'archive', 'offline': true}),
      unit: saved.first,
      units: saved,
    );
    addTearDown(offline.dispose);
    expect(offline.chapters.map((u) => u.id), ['1', '4']);
  });

  test('reader restores page, offset, mode and bookmark and traverses overlapping API pages', () async {
    final root = await Directory.systemTemp.createTemp('nova-resume-');
    final paths = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(root.path);
    Hive.init(root.path);
    addTearDown(() async {
      PathProviderPlatform.instance = paths;
      await Hive.close();
      await root.delete(recursive: true);
    });
    final catalog = _Chapters();
    addTearDown(catalog.close);
    await SocialService.instance.init();
    final tracking = ContentTracking.instance..start();
    final book = ContentItem.fromMap({
      'kind': 'manhwa',
      'id': 'book:garden',
      'title': 'Garden',
    });
    NovaReaderController open() => NovaReaderController(
      item: book,
      units: [for (var i = 1; i <= 3; i++) catalog.chapter(i)],
      unit: catalog.chapter(3),
      nextPage: 1,
      repository: catalog,
    );
    final first = open();
    await first.start();
    expect(tracking.ready, isTrue);
    expect(first.count, 601);
    await tracking.setHistory(true);
    first.settings.mode = ReadingMode.continuous;
    first.savePreferences();
    first.viewed(483, .51, atEnd: false);
    await first.toggleMark(484);
    first.dispose();
    await (await appBox()).close();
    final restored = open();
    addTearDown(restored.dispose);
    await restored.start();
    expect(restored.settings.mode, ReadingMode.continuous);
    expect(restored.index, 483);
    expect(restored.fraction, .51);
    expect(restored.marks, {484});
    await restored.adjacent(1);
    expect(restored.active?.id, '4');
    expect(restored.chapters.map((c) => c.id), ['1', '2', '3', '4']);
    expect(restored.next, isFalse);
    expect(restored.marks, isEmpty);
    expect(restored.index, 0);
    await restored.adjacent(-1);
    expect(restored.index, 483);
    expect(restored.fraction, .51);
    expect(restored.marks, {484});
    await restored.open(ContentUnit.fromMap({'id': '3', 'pageCount': 602}));
    expect(restored.error, 'invalid_page');
    expect(restored.active, isNull);
    await restored.open(catalog.chapter(3), refresh: true);
    expect(restored.index, 483);
    expect(restored.fraction, .51);
    expect(restored.marks, {484});
    await tracking.progress(
      book,
      catalog.chapter(3),
      position: 484,
      total: 601,
      fraction: .73,
    );
    await restored.open(catalog.chapter(3));
    expect(restored.fraction, .73, reason: 'A newer offset on the same page wins');
    final spread = ContentUnit.fromMap({
      'id': 'spread',
      'license': 'CC0',
      'pages': [for (var i = 1; i <= 4; i++) 'https://example.org/$i.jpg'],
    });
    restored.settings.mode = ReadingMode.spread;
    await restored.open(spread);
    restored.viewed(0, 0, atEnd: false);
    restored.viewed(2, 0, atEnd: true);
    restored.flush();
    expect(tracking.position(book.id, spread.id), 4);
    expect(tracking.completed(book.id, spread.id), isTrue);
    final strip = ContentUnit.fromMap({
      'id': 'strip',
      'license': 'CC0',
      'pages': ['https://example.org/strip.jpg'],
    });
    await restored.open(strip);
    restored.viewed(0, 0, atEnd: true);
    expect(tracking.position(book.id, strip.id), 1);
    expect(tracking.completed(book.id, strip.id), isFalse);
    restored.flush();
    expect(tracking.completed(book.id, strip.id), isTrue);
    await restored.open(catalog.chapter(3));
    restored.viewed(490, .26, atEnd: false);
    restored.viewed(520, .54, atEnd: false);
    await tracking.setHistory(false);
    await restored.toggleMark(484);
    await restored.toggleMark(32);
    expect(restored.marks, {32});
    expect(tracking.bookmarks(book.id, '3')!['484'], isNegative);
    await tracking.bookmark(book, '3', 12, true);
    expect(restored.marks, {12, 32});
    await tracking.setHistory(true);
    restored.flush();
    expect(tracking.position(book.id, '3'), 491);
    await restored.open(ContentUnit.fromMap({
      ...catalog.chapter(3).data,
      'provider': 'another',
    }));
    expect(restored.error, 'rights');
    expect(restored.active, isNull);
  });
}
