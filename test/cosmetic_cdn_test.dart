import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/features/cosmetics/cache/cosmetic_cache_manager.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/features/cosmetics/services/cosmetic_cdn_service.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('nova-cdn-'));
  tearDown(() async => dir.delete(recursive: true));
  String hash(List<int> bytes) => sha256.convert(bytes).toString();
  final thumb = File('assets/decorations/thumbnails/headset.webp')
      .readAsBytesSync();
  final motion = File('assets/decorations/animated/headset.webp')
      .readAsBytesSync();
  Map<String, dynamic> ref(String folder, Uint8List bytes) => {
    'path': '$folder/${hash(bytes)}.webp',
    'sha256': hash(bytes),
    'bytes': bytes.length,
  };
  final row = {
    'slot': 'avatar',
    'id': 'headset',
    'collection': 'Anime',
    'title': 'Headset',
    'thumbnail': ref('thumbnails', thumb),
    'motion': ref('avatar-decorations', motion),
  };
  Uint8List manifest(List items) =>
      utf8.encode(jsonEncode({'version': '3.1', 'items': items}));
  final data = manifest([row]);
  final config = {
    'cdnBaseUrl': 'https://cdn.example.test/media/',
    'catalogSha256': hash(data),
  };

  test(
    'rejects duplicates, misplaced slots and media outside the CDN prefix',
    () {
      for (final rows in [
        [row, row],
        [
          {...row, 'slot': 'nameplate'},
        ],
        [
          {
            ...row,
            'thumbnail': {...ref('thumbnails', thumb), 'path': '../evil.webp'},
          },
        ],
        [
          {
            ...row,
            'motion': {...ref('avatar-decorations', motion), 'bytes': 8388609},
          },
        ],
      ]) {
        expect(
          () => CosmeticItem.decode(manifest(rows)),
          throwsFormatException,
        );
      }
    },
  );

  test('a stale catalog cannot revive removed IDs or hide unrelated slots', () {
    final rows = [
      for (final (slot, id, collection, folder) in [
        ('avatar', 'nova_fern', 'Galaxy', 'avatar-decorations'),
        ('avatar', 'avatar_fall', 'Seasonal', 'avatar-decorations'),
        ('avatar', 'avatar_fern', 'Nature', 'avatar-decorations'),
        ('effect', 'effect_kyoto', 'Anime', 'profile-effects'),
        ('effect', 'effect_fall', 'SEASONAL', 'profile-effects'),
        ('effect', 'effect_old', 'Nova', 'profile-effects'),
        ('effect', 'effect_origin', 'Nova ORIGINALS', 'profile-effects'),
        ('effect', 'effect_super', 'Supernova', 'profile-effects'),
        ('effect', 'effect_1220432740638523543', 'Nature', 'profile-effects'),
        ('nameplate', 'nameplate_ice', 'Seasonal', 'nameplates'),
        ('avatar', 'avatar_nova', 'Nova', 'avatar-decorations'),
      ])
        {
          ...row,
          'slot': slot,
          'id': id,
          'collection': collection,
          'motion': ref(folder, motion),
        },
    ];
    expect(CosmeticItem.decode(manifest(rows)).keys, [
      'effect_super',
      'effect_1220432740638523543',
      'nameplate_ice',
      'avatar_nova',
    ]);
  });

  test('app bootstrap and the old Nova cache open originals without overriding account pins', () async {
    const production = 'https://ai.axiomcreative.xyz';
    const old = 'cfa582329d45fe342be0f8007743e6cfcf6f319cd1f0c607f435f546adf3b255';
    const originals = '1f6b9a60d25a6e387fa277068fe1fa6ae0905274d7216bed302f99e5123ec02b';
    final requests = <Uri>[];
    final cdn = NovaCosmeticCdnService(
      client: MockClient((request) async {
        requests.add(request.url);
        return http.Response('', 404);
      }),
      cache: NovaCosmeticCacheManager(directory: dir),
    )..useAppDefaults();
    addTearDown(cdn.dispose);
    await cdn.refresh();
    expect(requests.single.toString(), '$production/cosmetics/manifests/$originals.json');
    cdn.configure({'cdnBaseUrl': '$production/', 'catalogSha256': old});
    await cdn.refresh(force: true);
    expect(requests.last, requests.first);
    final pin = hash(motion);
    cdn.configure({'catalogSha256': old, 'originalsSha256': pin});
    await cdn.refresh();
    expect(requests.last.toString(), '$production/cosmetics/manifests/$pin.json');
    cdn.configure({...config, 'catalogSha256': old});
    await cdn.refresh();
    expect(requests.last.toString(), 'https://cdn.example.test/media/cosmetics/manifests/catalog-v3.1.json');
    final count = requests.length;
    cdn.configure({'enabled': false});
    await cdn.refresh();
    expect(cdn.configured, isFalse);
    expect(requests.length, count);
  });

  test('manifest pin, lazy media, concurrent retry, corrupt disk repair and offline fallback', () async {
    var online = true;
    var requests = 0;
    final paths = <String>[];
    NovaCosmeticCdnService open() {
      final client = MockClient((request) async {
        paths.add(request.url.path);
        if (!online) return http.Response('', 404);
        if (request.url.path.endsWith('.json'))
          return http.Response.bytes(data, 200);
        if (request.url.path.contains('/thumbnails/')) {
          if (++requests == 1)
            return http.Response.bytes(Uint8List(thumb.length), 200);
          return http.Response.bytes(thumb, 200);
        }
        return http.Response.bytes(motion, 200);
      });
      return NovaCosmeticCdnService(
        client: client,
        cache: NovaCosmeticCacheManager(directory: dir),
      )..configure(config);
    }

    final cdn = open();
    await cdn.refresh();
    expect(paths, ['/media/cosmetics/manifests/catalog-v3.1.json']);
    final item = cdn.catalog.value['headset']!;
    final results = await Future.wait(
      List.generate(10, (_) => cdn.load(item.thumbnail)),
    );
    expect(results.every((bytes) => identical(bytes, results.first)), isTrue);
    expect(hash(results.first), item.thumbnail.sha256);
    expect(requests, 2);
    expect(paths.any((path) => path.contains('avatar-decorations/')), isFalse);
    expect(hash(await cdn.load(item.motion)), item.motion.sha256);
    cdn.dispose();
    await File('${dir.path}/${item.thumbnail.sha256}')
        .writeAsBytes(Uint8List(thumb.length));
    final repaired = open();
    expect(hash(await repaired.load(item.thumbnail)), item.thumbnail.sha256);
    expect(requests, 3);
    repaired.dispose();
    online = false;
    await for (final file in dir.list()) {
      await File(file.path)
          .setLastModified(DateTime.now().subtract(const Duration(days: 10)));
    }
    final offline = open();
    await offline.refresh();
    expect(offline.failed, isTrue);
    expect(offline.catalog.value.keys, ['headset']);
    expect(hash(await offline.load(item.motion)), item.motion.sha256);
    offline.dispose();
    online = true;
    final changed = open()
      ..configure({...config, 'catalogSha256': hash(thumb)});
    await changed.refresh();
    expect(changed.catalog.value, isEmpty);
    expect(changed.failed, isTrue);
    changed.dispose();
  });

  test('memory pressure releases bytes and disk evicts the least recently used asset', () async {
    final cache = NovaCosmeticCacheManager(
      directory: dir,
      diskLimit: 32,
      memoryLimit: 32,
    );
    final blobs = [
      for (final i in [1, 2, 3]) Uint8List(16)..fillRange(0, 16, i),
    ];
    final keys = blobs.map(hash).toList();
    for (final i in [0, 1, 2]) {
      if (i == 2) expect(cache.hot(keys[0]), blobs[0]);
      cache.remember(keys[i], blobs[i]);
      await cache.put(keys[i], blobs[i]);
    }
    expect(cache.hot(keys[1]), isNull);
    expect(await cache.read(keys[1], 16), isNull);
    expect(cache.hot(keys[0]), blobs[0]);
    cache.didHaveMemoryPressure();
    expect(cache.hot(keys[0]), isNull);
    expect((await cache.read(keys[0], 16))?.data, blobs[0]);
    cache.dispose();
  });

  if (const bool.fromEnvironment('NOVA_RENDER_CATALOG')) {
    test('full local catalog resolves the correct slot and all content hashes', () async {
      const base = 'output/cosmetics';
      final bytes = await File('$base/manifests/catalog-v3.1.json')
          .readAsBytes();
      final rss = ProcessInfo.currentRss;
      final watch = Stopwatch()..start();
      final items = CosmeticItem.decode(bytes);
      watch.stop();
      final after = ProcessInfo.currentRss;
      for (final (slot, expected) in [
        (DecorationSlot.avatar, 16),
        (DecorationSlot.effect, 383),
        (DecorationSlot.nameplate, 321),
      ]) {
        expect(items.values.where((e) => e.slot == slot).length, expected);
      }
      print(
        'Catalog ${items.length} records: ${watch.elapsedMicroseconds} us; test process RSS $rss -> $after bytes',
      );
      for (final item in items.values) {
        for (final asset in [item.thumbnail, item.motion]) {
          final file = File('$base/${asset.path}');
          expect(await file.length(), asset.bytes);
          expect(
            (await sha256.bind(file.openRead()).first).toString(),
            asset.sha256,
          );
        }
      }
    }, timeout: const Timeout(Duration(minutes: 4)));
  }
}
