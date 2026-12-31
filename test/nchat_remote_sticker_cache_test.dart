import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';

class _Catalog extends Fake implements StickerCatalogService {
  int refreshes = 0;

  @override
  Future<void> load({bool force = false}) async {
    if (force) refreshes++;
  }

  @override
  CatalogSticker? findById(String packId, String stickerId, int assetVersion) =>
      packId == 'cats' && stickerId == 'wave' ? const CatalogSticker(
          fileUniqueId: 'wave', emoji: '', format: 'png', order: 0,
          url: 'https://cdn.example/image?token=renewed') : null;
}

class _Telegram extends Fake implements TelegramStickerService {
  int links = 0;
  String? stale;

  @override
  Future<String?> resolve(String reference) async =>
      'https://cdn.example/stickers/file/${++links}.webm';

  @override
  void invalidateLink(String reference, String url) => stale = url;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Uint8List png;
  late MockClient client;
  late List<Duration> delays;
  late int calls;
  late _Catalog catalog;
  const oldUrl = 'https://cdn.example/image?token=first';
  const newUrl = 'https://cdn.example/image?token=renewed';

  StickerCacheService cache({
    int maxFiles = 32,
    int memoryEntries = 8,
    Duration timeout = const Duration(seconds: 5),
  }) => StickerCacheService(
    storage: () async => root,
    client: () => client,
    catalog: catalog,
    maxFiles: maxFiles,
    memoryEntries: memoryEntries,
    requestTimeout: timeout,
    delay: (duration) async => delays.add(duration),
  );

  setUpAll(() async {
    png = await File('lib/assets/images/ghost.png').readAsBytes();
  });
  setUp(() async {
    root = await Directory.systemTemp.createTemp('nova-remote-stickers-');
    await Hive.openBox(HiveBox.kumaanime.boxName, bytes: Uint8List(0));
    calls = 0;
    catalog = _Catalog();
    delays = [];
    client = MockClient((request) async {
      calls++;
      return http.Response.bytes(png, 200);
    });
  });
  tearDown(() async {
    await Hive.close();
    await root.delete(recursive: true);
  });

  test('rotated catalog URLs coalesce, survive restart and isolate versions', () async {
    final store = cache();
    Future<CachedSticker?> read(StickerCacheService disk, String url, int version) =>
        disk.fetch(url, packId: 'cats', stickerId: 'wave', assetVersion: version);
    final hits = await Future.wait([
      read(store, oldUrl, 1),
      read(store, newUrl, 1),
    ]);
    expect(calls, 1);
    final original = hits.first!;
    expect(hits.last, same(original));
    expect(original.format, StickerFormat.png);
    expect(original.file!.path, isNot(contains('token')));
    expect((await read(store, newUrl, 2))!.file!.path, isNot(original.file!.path));
    expect(calls, 2);
    client = MockClient((request) async {
      calls++;
      throw const SocketException('offline');
    });
    final restored = await read(cache(), '', 1);
    expect(restored!.bytes, png);
    expect(calls, 2);
  });

  test('refreshes only expired catalog links and rejects ID collisions across origins', () async {
    final store = cache();
    client = MockClient((request) async {
      calls++;
      if (request.url.toString() == oldUrl) return http.Response('', 403);
      return http.Response.bytes(png, 200);
    });
    Future<CachedSticker?> read(String url) => store.fetch(url, packId: 'cats', stickerId: 'wave');
    final item = await read(oldUrl);
    expect(item!.bytes, png);
    expect(catalog.refreshes, 1);
    expect(await read(newUrl), same(item));
    await read('https://other.example/image?token=renewed');
    await read('https://cdn.example/image?id=other');
    expect(calls, 4);
  });

  test('same-length disk corruption cannot be served or poison a later hit', () async {
    final first = (await cache().fetch(oldUrl))!;
    final changed = Uint8List.fromList(png)..[60] ^= 1;
    await first.file!.writeAsBytes(changed);
    final replacement = await cache().fetch(oldUrl);
    expect(replacement!.bytes, png);
    expect(await replacement.file!.readAsBytes(), png);
    expect(calls, 2);
    expect((await cache().fetch(oldUrl))!.bytes, png);
    expect(calls, 2);
  });

  test('disk and memory evict the least recently accessed sticker', () async {
    final store = cache(maxFiles: 2, memoryEntries: 2);
    final a = (await store.fetch(oldUrl))!;
    final b = (await store.fetch(newUrl))!;
    expect(await store.fetch(oldUrl), same(a));
    await store.fetch('https://cdn.example/third');
    expect(await a.file!.exists(), isTrue);
    expect(await b.file!.exists(), isFalse);
    expect(await store.fetch(oldUrl), same(a));
    expect((await store.fetch(newUrl))!.bytes, png);
    expect(calls, 4);
  });

  test('memory eviction leaves the local file usable without redownloading', () async {
    final store = cache(memoryEntries: 1);
    final first = await store.fetch(oldUrl);
    await store.fetch(newUrl);
    final next = await store.fetch(oldUrl);
    expect(next, isNot(same(first)));
    expect(next!.bytes, png);
    expect(next.file!.path, first!.file!.path);
    expect(calls, 2);
  });

  test('link refresh is coalesced, scoped to the account and conditional on the stale URL', () async {
    var uid = 'alice';
    final store = NovaStore();
    addTearDown(store.close);
    final service = TelegramStickerService(
      store: store,
      memberUid: () => uid,
      post: (operation, body) async {
        expect(operation, 'stickers/link');
        expect(body['file_id'], 'sample');
        expect(body['alphaWebp'], isTrue);
        return http.Response('{"ok":true,"path":"stickers/file/key${++calls}.webm"}', 200);
      },
    );
    final links = await Future.wait([service.resolve('tg:sample'), service.resolve('sample')]);
    expect(calls, 1);
    expect(links.first, links.last);
    service.invalidateLink('tg:sample', links.first!);
    final renewed = await service.resolve('sample');
    expect(renewed, isNot(links.first));
    service.invalidateLink('sample', links.first!);
    expect(await service.resolve('sample'), renewed);
    expect(calls, 2);
    uid = 'bob';
    expect(await service.resolve('sample'), isNot(renewed));
    expect(calls, 3);
  });

  test('stale Telegram capabilities refresh and bytes beat .webm suffix', () async {
    final telegram = _Telegram();
    final animated = base64Decode(
      'UklGRowAAABXRUJQVlA4WAoAAAASAAAABwAAAwAAQU5JTQYAAAD/////AABBTk1GLAAAAAAAAAAA'
      'AAIAAAIAAGQAAANWUDhMFAAAAC8CgAAQDzD/8z//8x/wGIOI/ocBQU5NRiwAAAACAAAAAAACAAAC'
      'AABkAAAAVlA4TBQAAAAvAoAAEA8w//M///Mf8BiDiP6HAQ==');
    client = MockClient((request) async {
      calls++;
      expect(request.followRedirects, isFalse);
      return calls == 1 ? http.Response('', 404) : http.Response.bytes(animated, 200);
    });
    final result = await cache().fetch('tg:a_1', telegram: telegram);
    expect(telegram.stale, endsWith('/1.webm'));
    expect(telegram.links, 2);
    expect(result!.format, StickerFormat.animatedWebp);
    expect(calls, 2);
    expect((await cache().fetch('a_1', telegram: telegram))!.bytes, animated);
    expect(telegram.links, 2);
  });

  test('slow chunked responses propagate progress to coalesced listeners', () async {
    final more = Completer<void>();
    final started = Completer<void>();
    Stream<List<int>> body() async* {
      yield png.sublist(0, 256);
      await more.future;
      yield png.sublist(256);
    }
    client = MockClient.streaming((request, _) async {
      calls++;
      return http.StreamedResponse(body(), 200, contentLength: png.length);
    });
    final store = cache();
    final updates = <double>[];
    final other = <double>[];
    final first = store.fetch(oldUrl, onProgress: (value) {
      updates.add(value);
      if (!started.isCompleted) started.complete();
    });
    final second = store.fetch(oldUrl, onProgress: other.add);
    await started.future;
    expect(updates.first, closeTo(256 / png.length, 0.001));
    more.complete();
    expect((await first)!.bytes, png);
    expect(await second, same(await first));
    expect(other, updates);
    expect(other.last, 1);
    expect(calls, 1);
  });

  test('offline requests back off, finish, and retry after reconnection', () async {
    var online = false;
    final store = cache();
    client = MockClient((request) async {
      calls++;
      if (!online) throw const SocketException('offline');
      return http.Response.bytes(png, 200);
    });
    expect(await store.fetch(oldUrl), isNull);
    expect(calls, 3);
    expect(delays, hasLength(2));
    expect(delays.first, greaterThan(Duration.zero));
    expect(delays.last, delays.first * 2);
    online = true;
    expect((await store.fetch(oldUrl))!.bytes, png);
    expect(calls, 4);
  });

  test('a stalled response has a finite deadline and cannot publish late', () async {
    final stuck = Completer<http.Response>();
    client = MockClient((request) {
      calls++;
      return stuck.future;
    });
    final store = cache(timeout: const Duration(milliseconds: 15));
    expect(await store.fetch(oldUrl), isNull);
    expect(calls, 3);
    stuck.complete(http.Response.bytes(png, 200));
    client = MockClient((_) async => http.Response('', 404));
    expect(await store.fetch(oldUrl), isNull);
  });

  test('blocked transports, redirects, oversized streams and HTML are not cached', () async {
    final store = cache();
    for (final url in [
      'http://cdn.example/foo',
      'https://user:password@cdn.example/foo',
      'file:///private/foo',
      'https://127.0.0.1/foo',
      'tg:../file',
    ]) {
      expect(await store.fetch(url), isNull);
    }
    expect(calls, 0);
    client = MockClient.streaming((request, _) async {
      calls++;
      return switch (request.url.path) {
        '/unsafe' => http.StreamedResponse(const Stream.empty(), 302, headers: {'location': 'http://cdn.example/show'}),
        '/huge' => http.StreamedResponse(Stream.value(Uint8List(4 * 1024 * 1024 + 1)), 200),
        _ => http.StreamedResponse(Stream.value(utf8.encode('<html>expired</html>')), 200),
      };
    });
    for (final name in ['unsafe', 'huge', 'html']) {
      expect(await store.fetch('https://cdn.example/$name'), isNull);
    }
    expect(calls, 3);
    expect(await root.list(recursive: true).where((file) => file is File).isEmpty, isTrue);
  });

  test('identifies compressed and plain Lottie, GIF and still WebP without extensions', () async {
    final json = utf8.encode('{"v":"5.7.4","fr":24,"ip":0,"op":24,"w":64,"h":64,"layers":[]}');
    final samples = <String, (List<int>, StickerFormat)>{
      'json': (json, StickerFormat.lottie),
      'tgs': (gzip.encode(json), StickerFormat.lottie),
      'gif': (base64Decode('R0lGODlhAQABAIAAAAAAAP///ywAAAAAAQABAAACAUwAOw=='), StickerFormat.gif),
      'opaque': (base64Decode(
        'GkXfo59ChoEBQveBAULygQRC84EIQoKEd2VibUKHgQJChYECGFOAZwH/////////EU2bdKtNu4tT'
        'q4QVSalmU6yBoU27i1OrhBZUrmtTrIG7TbuMU6uEElTDZ1OsggEI7AEAAAAAAABoAAAAAAAAAAAA'
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
        'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAVSalmlSrXsYMPQkBNgIRMYXZm'
        'V0GETGF2ZhZUrmvIrgEAAAAAAAA/14EBc8WIAAAAAAAAAAGcgQAitZyDdW5kiIEAhoVWX1ZQOIOB'
        'ASPjg4Q7msoA4JCwgQi6gQSagQJVsIRVuYEBElTDZ6xzc6ljwItjxYgAAAAAAAAAAWfImEWjh0VO'
        'Q09ERVJEh4tMYXZjIGxpYnZweB9DtnWy54EAo62BAACAMAIAnQEqCAAEAAvHCIWFiJmEiD+CAnT0'
        'b0+A/su1yfpe/UT2Ed98wAA='), StickerFormat.webm),
      'static': (await File('assets/img/bunny/48.webp').readAsBytes(), StickerFormat.webp),
    };
    final store = cache();
    client = MockClient((request) async => http.Response.bytes(samples[request.url.pathSegments.single]!.$1, 200));
    for (final sample in samples.entries) {
      final hit = (await store.fetch('https://cdn.example/${sample.key}'))!;
      expect(hit.format, sample.value.$2);
      if (hit.format == StickerFormat.lottie) expect(hit.bytes, json);
    }
    client = MockClient((_) async => http.Response.bytes(gzip.encode(Uint8List(4194305)), 200));
    expect(await store.fetch('https://cdn.example/invalid'), isNull);
  });
}
