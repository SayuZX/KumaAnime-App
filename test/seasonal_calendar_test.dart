import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';

class _CalendarStore extends SeasonalRepository {
  final auth = StreamController<(String, bool)?>.broadcast(sync: true);
  final config = StreamController<Map<String, dynamic>?>.broadcast(sync: true);

  @override
  Stream<(String, bool)?> sessions() => auth.stream;
  @override
  Stream<Map<String, dynamic>?> updates() => config.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SeasonalCalendar calendar;
  late List<Map> rows;
  setUpAll(() async {
    calendar = await SeasonalCalendar.load();
    rows = (jsonDecode(
      await rootBundle.loadString('assets/seasonal/calendar.json'),
    ) as List).cast<Map>();
  });

  test('every civil day in 2027 starts and ends on the correct instant in each Indonesian zone', () {
    expect(rows, hasLength(144));
    expect(calendar.events.where((event) => event.holiday), hasLength(18));
    expect(
      calendar.events.where((event) => event.titleEn == event.title),
      isEmpty,
    );
    for (final (zone, offset) in [
      (NovaZone.wib, 7),
      (NovaZone.wita, 8),
      (NovaZone.wit, 9),
    ]) {
      final schedule = calendar.configured({'zone': zone.name.toUpperCase()});
      var days = 0, entries = 0;
      final start = DateTime.utc(2027).subtract(Duration(hours: offset));
      expect(
        schedule.on(start.subtract(const Duration(milliseconds: 1))),
        isEmpty,
      );
      for (var index = 0; index < 365; index++) {
        final instant = start.add(Duration(days: index));
        final date = DateTime.utc(
          2027,
          1,
          index + 1,
        ).toIso8601String().substring(0, 10);
        final expected = rows.where((row) => row['date'] == date).toList();
        final today = schedule.on(instant);
        expect(
          today.map((e) => (e.title, e.asset.split('/').last, e.holiday)),
          unorderedEquals(
            expected.map((r) => (r['title'], r['asset'], r['holiday'])),
          ),
          reason: '$zone $date',
        );
        if (today.any((event) => event.holiday))
          expect(today.first.holiday, isTrue);
        if (today.isNotEmpty) days++;
        entries += today.length;
        final end = instant
            .add(const Duration(days: 1))
            .subtract(const Duration(milliseconds: 1));
        expect(schedule.on(end), today);
        expect(zone.untilMidnight(end), const Duration(milliseconds: 1));
        expect(schedule.on(instant.toLocal()), today);
      }
      expect((days, entries), (126, 144));
      expect(schedule.on(start.add(const Duration(days: 365))), isEmpty);
    }
  });

  test('every bundled design is an original transparent 144px still, with no masters or campaign in the collection', () async {
    final paths = calendar.events.map((event) => event.asset).toSet();
    expect(paths, hasLength(112));
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    expect(
      manifest.listAssets().where(
        (key) => key.startsWith('assets/seasonal/badges/'),
      ),
      unorderedEquals(paths),
    );
    for (final path in paths) {
      final data = await rootBundle.load(path);
      expect(data.getUint32(8), 0x57454250, reason: path);
      final codec = await ui.instantiateImageCodec(Uint8List.sublistView(data));
      final image = (await codec.getNextFrame()).image;
      try {
        expect(
          (image.width, image.height, codec.frameCount),
          (144, 144, 1),
          reason: path,
        );
        final rgba = (await image.toByteData())!;
        var clear = false, visible = false;
        for (var i = 3; i < rgba.lengthInBytes && !(clear && visible); i += 4) {
          final alpha = rgba.getUint8(i);
          if (alpha == 0) clear = true;
          if (alpha >= 200) visible = true;
        }
        expect(clear && visible, isTrue, reason: path);
      } finally {
        image.dispose();
        codec.dispose();
      }
    }
  });

  const leap = {
    'date': '2028-02-29',
    'asset': '112.webp',
    'title': 'Hari Kabisat',
    'titleEn': 'Leap Day',
    'holiday': true,
  };
  test('complete backend years, strict validation, leap day and an explicit empty year', () {
    final override = calendar.configured({
      'zone': 'WITA',
      'calendars': {
        '2027': [],
        '2028': [
          {...leap, 'asset': '99.webp', 'holiday': false},
          leap,
        ],
      },
    });
    expect(override.on(DateTime.utc(2027)), isEmpty);
    expect(override.on(DateTime.utc(2028, 2, 28, 15, 59, 59)), isEmpty);
    final events = override.on(DateTime.utc(2028, 2, 28, 16));
    expect(events.map((event) => event.id), ['nova_day_112', 'nova_day_99']);
    expect(events.first.name('en'), 'Leap Day');
    for (final invalid in [
      {'zone': 'UTC'},
      {'zone': null},
      {'calendars': null},
      {
        'calendars': {
          '2027': [leap],
        },
      },
      {
        'calendars': {
          '2028': [leap, leap],
        },
      },
      {
        'calendars': {'2028': List.filled(513, leap)},
      },
      {
        'calendars': {'2100': []},
      },
      {
        'calendars': {'2026': []},
      },
      {
        'calendars': {for (var i = 0; i < 9; i++) '${2027 + i}': []},
      },
      for (final patch in [
        {'asset': '113.webp'},
        {'asset': '01.png'},
        {'asset': '../01.webp'},
        {'title': ''},
        {'date': '2028-02-30'},
        {'date': '2028-2-29'},
        {'titleEn': null},
        {'holiday': 'yes'},
      ])
        {
          'calendars': {
            '2027': [],
            '2028': [
              {...leap, ...patch},
            ],
          },
        },
    ]) {
      expect(calendar.configured({'zone': 'WIT', ...invalid}), same(calendar));
    }
  });

  test('live configuration retains offline data, falls back on deletion and clears on session changes', () async {
    final store = _CalendarStore();
    final service = SeasonalEventService(store);
    addTearDown(store.config.close);
    addTearDown(store.auth.close);
    addTearDown(service.dispose);
    await service.start();
    store.auth.add(('owner', false));
    store.config.add({
      'zone': 'WITA',
      'calendars': {
        '2028': [leap],
      },
    });
    store.config.addError(Exception('offline'));
    expect(
      service.value.on(DateTime.utc(2028, 2, 29)).single.title,
      'Hari Kabisat',
    );
    store.config.add(null);
    expect(service.value, same(calendar));
    store.config.add({'zone': 'WIT'});
    expect(service.value.zone, NovaZone.wit);
    store.auth.add(null);
    expect(store.config.hasListener, isFalse);
    expect(service.value, same(calendar));
  });

  testWidgets(
    'one scheduler rotates three occasions only on demand and recomputes the day on resume',
    (tester) async {
      var time = DateTime.utc(2027, 5, 19, 17);
      final days = <String>[];
      final scheduler = SeasonalScheduler(
        now: () => time,
        onDay: (_, day) => days.add(day),
      );
      void schedule({bool visible = true, bool enabled = true}) =>
          scheduler.update(
            calendar: calendar,
            visible: visible,
            enabled: enabled,
            motion: true,
          );
      schedule();
      final first = scheduler.primary.value!;
      expect(first.holiday, isTrue);
      final observed = <String>[];
      void observe() => observed.add(scheduler.current.value!.id);
      scheduler.current.addListener(observe);
      for (var i = 0; i < 3; i++) {
        time = time.add(const Duration(seconds: 10));
        await tester.pump(const Duration(seconds: 10));
      }
      expect(observed, [
        ...calendar.on(time).skip(1).map((e) => e.id),
        first.id,
      ]);
      scheduler.current.removeListener(observe);
      await tester.pump(const Duration(seconds: 20));
      expect(scheduler.current.value, same(first));
      schedule(visible: false);
      time = DateTime.utc(2027, 5, 21, 17);
      await tester.pump(const Duration(days: 2));
      expect(days, ['2027-05-20']);
      schedule();
      expect(scheduler.primary.value, isNull);
      time = DateTime.utc(2027, 5, 26, 17);
      schedule(enabled: false);
      expect(days.last, '2027-05-27');
      expect(scheduler.primary.value, isNull);
      schedule();
      expect(scheduler.primary.value?.title, 'Hari Jamu Nasional');
      scheduler.dispose();
    },
  );
}
