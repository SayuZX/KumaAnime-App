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
  }) async => ContentUnits(items: [chapter(page)], more: page < 2);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('reader restores page, offset, mode and bookmark after reopening, and moves past an overlapping first page', () async {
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
      units: [catalog.chapter(1)],
      unit: catalog.chapter(1),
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
    expect(restored.active?.id, '2');
    expect(restored.chapters.map((c) => c.id), ['1', '2']);
    expect(restored.marks, isEmpty);
    expect(restored.index, 0);
    await restored.adjacent(-1);
    expect(restored.index, 483);
    expect(restored.fraction, .51);
    expect(restored.marks, {484});
    await restored.open(ContentUnit.fromMap({'id': '1', 'pageCount': 602}));
    expect(restored.error, 'invalid_page');
    expect(restored.active, isNull);
    await restored.open(catalog.chapter(1), refresh: true);
    expect(restored.index, 483);
    expect(restored.fraction, .51);
    expect(restored.marks, {484});
  });
}
