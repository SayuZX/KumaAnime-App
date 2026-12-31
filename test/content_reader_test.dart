import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/reader/images.dart';
import 'package:kumaanime/features/content/reader/reading.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1);
  ContentUnit chapter(
    String id,
    int number, {
    Map<String, dynamic> data = const {},
  }) => ContentUnit.fromMap({
    'id': id,
    'number': number,
    'license': 'Public domain',
    'pages': ['https://upload.wikimedia.org/page.jpg'],
    ...data,
  });
  void check(ContentUnit unit, {bool local = false}) =>
      validateChapter(unit, id: 'a', local: local, now: now);

  test('rejects remote file injection, mixed local/remote and mismatched chapter responses', () {
    for (final pages in [
      ['file:///private/read.jpg'],
      ['https://upload.wikimedia.org/page.jpg', 'file:///private/local.png'],
      ['http://images.example.com/a'],
      ['https://test@example.org/path'],
      ['https://example.org/1', '', 'https://example.org/3'],
    ]) {
      expect(
        () => check(chapter('a', 1, data: {'pages': pages})),
        throwsA(isA<ContentFailure>()),
      );
    }
    expect(() => check(chapter('b', 2)), throwsA(isA<ContentFailure>()));
    expect(
      () => check(chapter('a', 1), local: true),
      throwsA(isA<ContentFailure>()),
    );
    expect(
      () => check(chapter('a', 1, data: {'license': ''})),
      throwsA(isA<ContentFailure>()),
    );
  });
  test(
    'rejects unreleased or encrypted pages before a reader can display them',
    () {
      for (final data in [
        {'drm': 'protected'},
        {'encrypted': true},
        {'pageCount': 3},
        {'release': 'invalid'},
        {'release': now.add(const Duration(days: 1)).toIso8601String()},
      ]) {
        expect(
          () => check(chapter('a', 1, data: data)),
          throwsA(isA<ContentFailure>()),
        );
      }
    },
  );
  test('a local file still needs an explicit download grant', () {
    final data = {
      'pages': ['file:///private/downloads/page.jpg'],
    };
    expect(
      () => check(chapter('a', 1, data: data), local: true),
      throwsA(isA<ContentFailure>().having((e) => e.code, 'code', 'rights')),
    );
    check(chapter('a', 1, data: {...data, 'downloadable': true}), local: true);
  });
  test('illustrated editions reject mismatched text without shifting page captions', () {
    for (final invalid in <Object>[
      'not an array',
      ['first', 'extra'],
      [null],
      ['x' * 2001],
    ]) {
      final unit = chapter('a', 1, data: {'pageCaptions': invalid});
      expect(() => check(unit), throwsA(isA<ContentFailure>()));
    }
    check(chapter('a', 1, data: {'pageCaptions': ['']}));
  });
  test('fractional chapter order matches the detail page', () {
    final chapters = orderedChapters([
      chapter('half', 1, data: {'number': 1.5}),
      chapter('whole', 1),
    ]);
    expect(chapters.first.id, 'whole');
  });
  test('earliest local grant wins even when playback URLs live longer', () {
    final data = {
      'expiresAt': now.add(const Duration(hours: 5)).toIso8601String(),
      'offlineExpiresAt': now.toIso8601String(),
      'downloadable': true,
      'pages': ['file:///private/downloads/page1.jpg'],
    };
    final local = chapter('a', 1, data: data);
    expect(chapterDeadline(local, local: true), now);
    expect(
      () => check(local, local: true),
      throwsA(isA<ContentFailure>().having((e) => e.code, 'code', 'expired')),
    );
    expect(
      () => check(
        chapter('a', 1, data: {...data, 'offlineExpiresAt': 'invalid'}),
        local: true,
      ),
      throwsA(isA<ContentFailure>()),
    );
  });
  test('chapter pagination retains specials and sorts 600+ chapters without mutating input', () {
    final entries = [
      for (var n = 624; n > 0; n--) chapter('$n', n),
      chapter('1a', 1),
      chapter('1', 1),
    ];
    final order = orderedChapters(entries);
    expect(order.take(3).map((u) => u.id), ['1', '1a', '2']);
    expect(order.last.id, '624');
    expect(entries.first.id, '624');
    expect(
      orderedChapters([chapter('special', 0), chapter('3', 3), chapter('2', 2)])
          .map((u) => u.id),
      ['special', '3', '2'],
    );
  });
  test(
    'a synchronized position cannot reuse the offset of a different page',
    () {
      expect(savedFraction({'page': 5, 'fraction': .73}, 5), .73);
      expect(savedFraction({'page': 5, 'fraction': .73}, 6), 0);
      expect(savedFraction({'page': 5, 'fraction': double.nan}, 5), 0);
    },
  );
  test('continuous scroll anchors survive delayed measurement above the visible page', () {
    final layout = StripLayout(700, 500);
    final current = layout.starts[360] + 250;
    final corrected = layout.measure(359, 10800, current);
    expect(layout.pageAt(corrected), 360);
    expect(corrected - layout.starts[360], 250);
    expect(layout.measure(400, 700, corrected), corrected);
    expect(layout.pageAt(layout.height), 699);
    expect(layout.pageAt(-15), 0);
    expect(layout.pageAt(layout.starts[359] + 10799), 359);
  });
  test('low memory long-image strips are contiguous, bounded and cover the last source row', () {
    const budget = ReaderBudget(low: true, quality: ReaderQuality.high);
    const bounds = (top: 9, left: 40, right: 1480, bottom: 125123);
    final width = budget.width(2800);
    final tile = budget.tileHeight(bounds.width, width);
    var next = bounds.top;
    for (var y = 0; y < bounds.height; y += tile) {
      final strip = bounds.slice(y, tile);
      expect(strip.top, next);
      expect(
        strip.height * width * width / bounds.width,
        lessThanOrEqualTo(budget.pixels),
      );
      expect(strip.left, bounds.left);
      next = strip.bottom;
    }
    expect(next, bounds.bottom);
    expect(tile, lessThan(bounds.height));
  });
  test('margin crop keeps blank pages and protects edge lettering', () {
    const bounds = (top: 0, left: 0, right: 300, bottom: 300);
    final pixels = Uint8List(30 * 30 * 4)..fillRange(0, 30 * 30 * 4, 255);
    expect(trimMargins(pixels, 30, 30, bounds), bounds);
    pixels[(7 * 30) * 4] = 0;
    final crop = trimMargins(pixels, 30, 30, bounds);
    expect(crop.left, 0);
    expect(crop.top, 50);
    expect(crop.bottom, 250);
  });
  test('RTL spreads do not reverse vertical modes; webtoon removes only its own gaps', () {
    final prefs = ReaderSettings(ContentKind.manga, {
      'rtl': true,
      'mode': 'spread',
      'spacing': 16,
    });
    expect(prefs.reverse, isTrue);
    expect(prefs.mode.step, 2);
    prefs.mode = ReadingMode.webtoon;
    expect(prefs.reverse, isFalse);
    expect(prefs.gap, 0);
    final restored = ReaderSettings(ContentKind.manga, prefs.serialize())
      ..mode = ReadingMode.continuous;
    expect(restored.gap, 16);
    expect(restored.reverse, isFalse);
    restored.mode = ReadingMode.horizontal;
    expect(restored.reverse, isTrue);
  });
}
