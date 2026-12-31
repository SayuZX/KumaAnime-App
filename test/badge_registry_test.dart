import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/badges/controllers/badge_controller.dart';
import 'package:kumaanime/features/badges/data/badge_decoder.dart';
import 'package:kumaanime/features/badges/data/badge_registry.dart';
import 'package:kumaanime/features/badges/repositories/badge_repository.dart';
import 'package:kumaanime/features/seasonal/models/seasonal_calendar.dart';

const _extra = {
  'id': 'nova_festival',
  'group': 'music',
  'name': {'en': 'Festival', 'id': 'Pesta musik'},
  'asset': 'https://cdn.nova.example/music/festival.webp',
};

Map<String, dynamic> _snapshot(BadgeRegistry registry, String owner, {
  List<String> equipped = const [],
  List<Map<String, Object>> extras = const [],
}) {
  final catalog = registry.withExtras(extras);
  return {
    'uid': owner,
    'now': 1798711145000,
    'xp': 800,
    'seasonXp': 50,
    'rank': 1,
    'seasonRank': 0,
    'thresholds': [0, 500, 1500, 3500, 7500, 15000, 30000, 60000, 100000, 200000],
    'multiplier': 1.5,
    'dailyXpLimit': 500,
    'history': [
      {'rank': 1, 'at': 1798711145000, 'xp': 800, 'seasonId': 'nova-1'},
    ],
    'seasonHistory': [],
    'extras': extras,
    'inventory': [
      for (final id in catalog.keys) {
        'id': id,
        'owned': id != 'nova_god',
        'obtainedAt': id == 'nova_god' ? null : 1798711145000,
        'source': id == 'nova_god' ? '' : 'achievement',
        'progress': id == 'nova_god' ? 800 : 1,
        'target': id == 'nova_god' ? 200000 : 1,
        'rarity': 'rare',
        'requirement': {'en': 'Finish', 'id': 'Selesaikan'},
        'hidden': false,
        'limited': false,
        'seasonal': false,
        'exclusive': false,
      },
    ],
    'equipped': equipped,
    'fresh': ['nova_first_light'],
    'events': [
      {
        'id': 'first', 'key': 'event_first_0', 'kind': 'event',
        'title': {'en': 'First', 'id': 'Pertama'},
        'description': {'en': 'Register', 'id': 'Daftar'},
        'banner': catalog['nova_first_light']!.asset,
        'start': 0, 'end': 0, 'target': 1, 'progress': 1, 'eligible': false,
        'claimedAt': 1798711145000, 'xp': 15, 'badgeIds': ['nova_first_light'],
        'history': [
          {'at': 1798711145000, 'xp': 15, 'badgeIds': ['nova_first_light']},
        ],
      },
    ],
    'missions': [],
  };
}

class _CatalogBundle extends CachingAssetBundle {
  bool corrupt = true;
  @override
  Future<ByteData> load(String key) => rootBundle.load(key);

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final original = await rootBundle.loadString(key);
    if (!corrupt || !key.contains('v2')) return original;
    final data = jsonDecode(original) as Map;
    data['badges'][1] = data['badges'][0];
    return jsonEncode(data);
  }
}

class _Repo extends BadgeRepository {
  _Repo(this.registry);
  final BadgeRegistry registry;
  final auth = StreamController<String?>.broadcast(sync: true);
  final changes = StreamController<Object?>.broadcast(sync: true);
  final audience = StreamController<Object?>.broadcast(sync: true);
  final online = StreamController<bool>.broadcast(sync: true);
  bool offline = false;
  @override
  Stream<bool> connectivity() => online.stream;
  final cache = <String, Map<String, dynamic>>{};
  final batches = <List<String>>[];
  final calls = <String>[];
  bool denied = false;
  Completer<Map<String, dynamic>>? pendingRows, pendingRead;

  @override
  Stream<String?> sessions() => auth.stream;
  @override
  Stream<Object?> revisions(String owner) => changes.stream;
  @override
  Stream<Object?> rowRevisions() => audience.stream;
  @override
  Map<String, dynamic>? cached(String uid) => cache[uid];
  @override
  Future<void> store(String owner, Map<String, dynamic>? data) async {
    if (data == null) {
      cache.remove(owner);
    } else {
      cache[owner] = data;
    }
  }

  @override
  Future<Map<String, dynamic>> request(
    String owner,
    String action,
    Map<String, dynamic> payload,
  ) async {
    calls.add('$owner:$action');
    if (offline) throw const NovaMemberException('unavailable', 'offline');
    if (denied) throw const NovaMemberException('permission-denied', 'denied');
    if (action == 'badgeRows') {
      final uids = List<String>.from(payload['uids']);
      batches.add(uids);
      if (pendingRows != null) return pendingRows!.future;
      return {
        'rows': {
          for (final uid in uids)
            if (uid != 'private') uid: ['rank_1', 'anime', 'nova_episode_explorer'],
        },
      };
    }
    if (action == 'badges' && pendingRead != null) return pendingRead!.future;
    final data = _snapshot(registry, owner,
      equipped: (payload['equipped'] as List<String>?) ?? const [],
    );
    if (action == 'ackBadges') {
      final seen = payload['ids'] as List<String>;
      data['fresh'] = (data['fresh'] as List<String>).where((id) => !seen.contains(id)).toList();
    }
    if (action == 'claimBadgeEvent' && payload['key'] == 'event_first_0') {
      data['xp'] = 815;
    }
    return data;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BadgeRegistry registry;
  setUp(() async {
    registry = BadgeRegistry();
    await registry.load();
  });

  test('all 76 mobile WebP files decode at 96px and match the asset manifest', () async {
    final catalog = registry.entries.where((badge) => badge.group != 'event');
    expect(catalog, hasLength(76));
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final paths = manifest.listAssets().where((path) =>
        path.startsWith('assets/nova_badges/') || path.startsWith('assets/nova_badges_v2/'));
    expect(paths, unorderedEquals([
      'assets/nova_badges/catalog.json', 'assets/nova_badges_v2/catalog.json',
      for (final badge in catalog) badge.asset,
    ]));
    final digests = <String>{};
    for (final badge in catalog) {
      final data = await rootBundle.load(badge.asset);
      expect(data.getUint32(8), 0x57454250, reason: badge.id);
      final bytes = Uint8List.sublistView(data);
      expect(digests.add(sha256.convert(bytes).toString()), isTrue, reason: badge.id);
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      expect((frame.image.width, frame.image.height), (96, 96), reason: badge.id);
      frame.image.dispose();
      codec.dispose();
    }
  });

  test('legacy IDs resolve to Vol. 02, never Vol. 01 Diamond or Legend', () {
    expect(registry.byId('start')!.name('id-ID'), 'Nova Cahaya Pertama');
    expect(registry.byId('anime')!.id, 'nova_episode_explorer');
    expect(registry.byId('seasonal_1798711145000')!.id, 'nova_season_star');
    expect(registry.byId('seasonal_invalid'), isNull);
    expect(registry.byId('rank_10'), isNull);
    expect(registry.byId('rank_4')!.id, 'nova_diamond');
    expect(registry.byId('rank_8')!.id, 'nova_legend');
    for (final name in ['diamond', 'legend']) {
      final achievement = registry.byId('nova_achievements_$name')!;
      expect(achievement.asset, isNot(registry.byId('nova_$name')!.asset));
      expect(achievement.group, 'achievements');
    }
    expect(registry.byId('nova_screen_kitsune')!.name('en'), 'Kitsune');
  });

  test('a duplicate ID cannot publish a partial catalog or poison subsequent loads', () async {
    final bundle = _CatalogBundle();
    final alternate = BadgeRegistry(bundle: bundle);
    await expectLater(alternate.load(), throwsFormatException);
    expect(alternate.entries, isEmpty);
    bundle.corrupt = false;
    await alternate.load();
    expect(alternate.byId('nova_episode_explorer'), isNotNull);
  });

  test('CDN extras are staged atomically with viewer, ownership and response validation', () {
    final data = _snapshot(registry, 'a', extras: [_extra], equipped: ['nova_festival']);
    expect(() => decodeBadges(registry, 'b', data), throwsFormatException);
    expect(() => decodeBadges(registry, 'a', {...data, 'equipped': ['nova_god']}), throwsFormatException);
    expect(registry.byId('nova_festival'), isNull);
    for (final bad in [
      {..._extra, 'id': 'nova_bronze'},
      {..._extra, 'id': 'nova_day_01'},
      {..._extra, 'group': 'rank'},
      {..._extra, 'asset': 'http://cdn.nova.example/festival.webp'},
      {..._extra, 'asset': 'https://cdn.nova.example/a/../b.webp'},
      {..._extra, 'asset': 'https://cdn.nova.example/b.webp?tracking'},
    ]) {
      expect(() => registry.withExtras([bad]), throwsFormatException);
    }
    expect(() => registry.withExtras([_extra, {..._extra, 'id': 'nova_second'}]), throwsFormatException);
    final snapshot = decodeBadges(registry, 'a', data);
    expect(registry.byId(snapshot.equipped.single)!.name('id'), 'Pesta musik');
    expect(snapshot.byId['nova_festival']!.requirement('id'), 'Selesaikan');
    expect(snapshot.events.single.title('id'), 'Pertama');
    expect(snapshot.events.single.history.single.badgeIds, ['nova_first_light']);
    expect(snapshot.history.single.rank, 1);
    expect(snapshot.byId['nova_god']!.owned, isFalse);
    expect(() => snapshot.equipped.clear(), throwsUnsupportedError);
    decodeBadges(registry, 'a', _snapshot(registry, 'a'));
    expect(registry.byId('nova_festival'), isNull);
  });

  group('member session', () {
    late BadgeController controller;
    late _Repo repo;
    void start() {
      repo = _Repo(registry);
      controller = BadgeController(repository: repo, registry: registry)..start();
    }
    tearDown(() async {
      controller.dispose();
      await repo.auth.close();
      await repo.changes.close();
      await repo.audience.close();
      await repo.online.close();
    });

    testWidgets('server day, revision, cached unlocks and account switching never confer local ownership', (tester) async {
      start();
      final calendar = SeasonalCalendar.bundled;
      const first = 'nova_day_08';
      final receipt = {
        'id': first, 'date': '2027-01-12', 'at': DateTime.utc(2027, 1, 11, 17).millisecondsSinceEpoch,
        'title': 'Hari Keselamatan dan Kesehatan Kerja', 'holiday': false,
      };
      final latest = _snapshot(registry, 'a', equipped: [first])
        ..['now'] = DateTime.utc(2027, 5, 1).millisecondsSinceEpoch
        ..['seasonal'] = [receipt]
        ..['fresh'] = [first];
      repo.offline = true;
      repo.auth.add('a');
      await tester.pump();
      expect(controller.error, 'unavailable');
      expect(controller.entry(first)?.owned, isFalse);
      repo.offline = false;
      repo.pendingRead = Completer();
      repo.online.add(true);
      await tester.pump();
      repo.pendingRead!.complete(latest);
      await tester.pump();
      expect(controller.inventory.where((entry) => entry.group == 'event'), hasLength(112));
      expect(controller.entry(first)?.owned, isTrue);
      expect(controller.entry(first)?.eventId, '2027-01-12');
      expect(controller.entry(first)?.name('id'), receipt['title']);
      expect(controller.row('a'), [first]);
      expect(controller.fresh, [first]);
      expect(controller.entry('nova_day_02')?.eventId, '2027-12-26');
      expect(controller.entry('nova_day_05')?.eventId, '2027-03-11');
      await expectLater(controller.equip(['nova_day_01']), throwsA(isA<NovaMemberException>()));
      repo.pendingRead = Completer();
      repo.changes.add(1);
      await tester.pump(const Duration(milliseconds: 550));
      repo.pendingRead!.complete({...latest, 'fresh': [], 'equipped': []});
      await tester.pump();
      expect(controller.fresh, isEmpty);
      expect(controller.row('a'), isEmpty);
      expect(controller.entry(first)?.obtainedAt, receipt['at']);
      repo.pendingRead = null;
      repo.auth.add('b');
      await tester.pump();
      expect(controller.entry(first)?.owned, isFalse);
      expect(controller.row('b'), isEmpty);
      final calls = repo.calls.length;
      controller.calendarChanged(calendar, '2027-01-01');
      await tester.pump();
      expect(repo.calls.skip(calls), ['b:badges']);
      expect(controller.entry('nova_day_01')?.owned, isFalse);
      for (final rows in [[receipt, receipt], [{...receipt, 'id': 'nova_day_113'}], [{...receipt, 'at': -1}]]) {
        expect(() => decodeBadges(registry, 'a', {...latest, 'seasonal': rows}), throwsFormatException);
      }
    });

    testWidgets('batch audience reads, deduplicate IDs, avoid unrelated rebuilds and clear on logout', (tester) async {
      start();
      repo.auth.add('a');
      await tester.pump();
      final row = controller.watchRow('friend');
      var updates = 0;
      row.addListener(() => updates++);
      for (var i = 0; i < 43; i++) {
        controller.row('viewer_$i');
        controller.row('viewer_$i');
      }
      controller.row('private');
      controller.row('a');
      controller.row('bad/path');
      await tester.pump(const Duration(milliseconds: 50));
      expect(repo.batches.map((batch) => batch.length), [40, 5]);
      expect(row.value, ['nova_silver', 'nova_episode_explorer']);
      expect(controller.row('private'), isEmpty);
      expect(updates, 1);
      repo.audience.add(1);
      await tester.pump(const Duration(milliseconds: 400));
      expect(repo.batches.last, ['friend']);
      expect(updates, 1);
      repo.auth.add(null);
      expect(row.value, isEmpty);
      expect(controller.inventory, isEmpty);
      expect(updates, 2);
    });

    testWidgets('ignore stale rows and stale inventory after account switches, including same UID re-entry', (tester) async {
      start();
      repo.pendingRead = Completer();
      repo.pendingRows = Completer();
      repo.auth.add('a');
      await tester.pump();
      final row = controller.watchRow('friend');
      await tester.pump(const Duration(milliseconds: 50));
      expect(repo.calls, ['a:badges', 'a:badgeRows']);
      final read = repo.pendingRead!, rows = repo.pendingRows!;
      repo.pendingRead = null;
      repo.pendingRows = null;
      repo.auth.add('b');
      repo.auth.add('a');
      await tester.pump();
      read.complete(_snapshot(registry, 'a', equipped: ['nova_first_light']));
      rows.complete({'rows': {'friend': ['nova_god']}});
      await tester.pump();
      expect(row.value, isEmpty);
      expect(controller.owner, 'a');
      expect(controller.equipped, isEmpty);
      expect(repo.cache['a']!['equipped'], isEmpty);
    });

    testWidgets('restore only the viewer cache, suppress stale unlocks and erase on denied reads', (tester) async {
      start();
      repo.cache['a'] = _snapshot(registry, 'a', equipped: ['nova_first_light']);
      repo.pendingRead = Completer();
      repo.auth.add('a');
      await tester.pump();
      expect(controller.equipped, ['nova_first_light']);
      expect(controller.fresh, isEmpty);
      repo.pendingRead!.completeError(const NovaMemberException('permission-denied', 'denied'));
      await tester.pump();
      expect(controller.inventory, isEmpty);
      expect(controller.row('a'), isEmpty);
      expect(repo.cache, isEmpty);
      repo.pendingRead = null;
      await controller.refresh();
      expect(controller.fresh, ['nova_first_light']);
      await controller.equip(['nova_first_light']);
      expect(controller.row('a'), ['nova_first_light']);
    });

    testWidgets('queued mutations use the committed server state, never optimistic rewards', (tester) async {
      start();
      repo.pendingRead = Completer();
      repo.auth.add('a');
      await tester.pump();
      final claimed = controller.claim('event_first_0');
      expect(controller.xp, 0);
      expect(repo.calls, ['a:badges']);
      repo.pendingRead!.complete(_snapshot(registry, 'a'));
      await claimed;
      expect(controller.xp, 815);
      expect(controller.fresh, ['nova_first_light']);
      repo.denied = true;
      await expectLater(controller.acknowledge(['start']), throwsA(isA<NovaMemberException>()));
      expect(controller.fresh, ['nova_first_light']);
      repo.denied = false;
      await controller.acknowledge(['start']);
      expect(controller.fresh, isEmpty);
    });

    testWidgets('changing viewer cancels queued writes before they reach the network', (tester) async {
      start();
      repo.pendingRead = Completer();
      repo.auth.add('a');
      await tester.pump();
      final mutation = expectLater(controller.claim('event_first_0'), throwsA(isA<NovaMemberException>()));
      final pending = repo.pendingRead!;
      repo.pendingRead = null;
      repo.auth.add('b');
      pending.complete(_snapshot(registry, 'a'));
      await mutation;
      await tester.pump();
      expect(repo.calls, ['a:badges', 'b:badges']);
      expect(controller.owner, 'b');
      expect(controller.xp, 800);
    });

    testWidgets('equip only unique owned badges, preserve ordering, debounce progression revisions', (tester) async {
      start();
      repo.auth.add('a');
      await tester.pump();
      for (final ids in [
        ['start', 'nova_first_light'],
        ['nova_god'],
        ['start', 'movie', 'music', 'world', 'social', 'anime'],
      ]) {
        await expectLater(controller.equip(ids), throwsA(isA<NovaMemberException>()));
      }
      await controller.equip(['rank_1', 'start']);
      expect(controller.row('a'), ['nova_silver', 'nova_first_light']);
      repo.changes..add(1)..add(2)..add(3);
      await tester.pump(const Duration(milliseconds: 600));
      expect(repo.calls, ['a:badges', 'a:equipBadges', 'a:badges']);
      expect(controller.row('a'), isEmpty);
    });
  });
}
