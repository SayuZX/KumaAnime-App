import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart'
    show MethodCall, MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/services/nova_world_cloud.dart';
import 'package:kumaanime/core/services/nova_world_store.dart';
import 'package:kumaanime/features/nova_world/bridge/nova_world_bridge.dart';
import 'package:kumaanime/features/nova_world/launcher/nova_world_launch.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kumaanime.app/nova_world');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  NovaWorldLaunch launch({
    bool guest = false,
    String server = 'wss://game.example/nova',
  }) => NovaWorldLaunch(
    uid: 'one',
    guest: guest,
    reduced: true,
    saver: false,
    server: server,
  );

  test('a guest upgrade never reuses an owner or sends credentials to an unsafe endpoint', () {
    final guest = launch(guest: true)
        .boot(const WorldSave(), idToken: 'not-for-guests');
    expect(guest['uid'], 'guest:one');
    expect(guest['token'], isEmpty);
    for (final url in [
      '',
      'ws://game.example',
      'https://game.example',
      'wss://',
      'wss://user:password@game.example',
      'wss://game.example#fragment',
      'wss://game.example:65536',
      'wss://game.example\\@other.example',
    ]) {
      final boot = launch(server: url)
          .boot(const WorldSave(), idToken: 'private');
      expect(boot['uid'], 'account:one');
      expect(boot['server'], isEmpty, reason: url);
      expect(boot['token'], isEmpty, reason: url);
    }
  });

  test('migration uses a local branch without replacing it with the metadata response', () {
    WorldSave save(int level) => WorldSave(
      payload: encodeWorldSave({
        'version': 1,
        'progress': {
          'player': {'level': level},
        },
      }),
      dirty: true,
    );
    final metadata = WorldSync(save(9), {
      'name': 'Luma 123456',
      'connected': true,
    });
    final game = launch(server: '');
    final local = save(7);
    final boot = game.boot(local, metadata: metadata, idToken: '');
    expect(boot['save'], local.decode());
    expect((boot['online'] as Map)['name'], 'Luma 123456');
    expect((boot['online'] as Map)['peers'], isEmpty);
    final fresh = game.boot(const WorldSave(), metadata: metadata, idToken: '');
    expect(fresh['save'], metadata.remote.decode());
    expect(
      () => game.boot(const WorldSave(payload: '{}'), idToken: ''),
      throwsFormatException,
    );
  });

  group('game activity', () {
    late Completer<bool> returned;
    late NovaWorldBridge bridge;
    late NovaJourneySummary summary;
    late Completer<String> refresh;
    late List<Map> sent;
    late List<int> photos;
    late int loaded;
    late List<String> haptics;

    Future<void> fromGame(
      String type, [
      Map<String, Object?> fields = const {},
    ]) async {
      final call = MethodCall('message', jsonEncode({'type': type, ...fields}));
      await messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(call),
        null,
      );
    }

    Future<bool> open() =>
        bridge.open(launch().boot(const WorldSave(), idToken: 'first'));

    setUp(() {
      returned = Completer<bool>();
      refresh = Completer<String>();
      summary = NovaJourneySummary();
      loaded = 0;
      photos = [];
      haptics = [];
      sent = [];
      bridge = NovaWorldBridge(
        refreshToken: () => refresh.future,
        onSummary: summary.update,
        onLoaded: () => loaded++,
        sharePhoto: (bytes) async => photos.add(bytes.length),
      );
      messenger.setMockMethodCallHandler(channel, (call) async {
        switch (call.method) {
          case 'open':
            return returned.future;
          case 'message':
            final value = call.arguments as String;
            if (value == 'heavy' || value == 'light') {
              haptics.add(value);
            } else {
              sent.add(jsonDecode(value) as Map);
            }
          case 'close':
            returned.complete(false);
        }
        return null;
      });
    });

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    test(
      'only a ready game can bootstrap, and refresh never resends the save',
      () async {
        final result = open();
        await fromGame('loaded');
        await fromGame('refresh_token');
        expect(loaded, 0);
        expect(sent, isEmpty);
        await fromGame('ready');
        await fromGame('ready');
        expect(sent.single['uid'], 'account:one');
        expect(sent.single['token'], 'first');
        await fromGame('loaded');
        await fromGame('loaded');
        expect(loaded, 1);
        refresh.complete('renewed');
        await fromGame('refresh_token');
        expect(sent.last, {'type': 'token', 'token': 'renewed'});
        returned.complete(true);
        expect(await result, isTrue);
      },
    );

    test('a cancelled startup cannot sign out the Flutter account', () async {
      final result = open();
      await fromGame('ready');
      returned.complete(true);
      expect(await result, isFalse);
    });

    test(
      'closing during a refresh drops the late token even after reopening',
      () async {
        final result = open();
        await fromGame('ready');
        final refreshing = fromGame('refresh_token');
        await bridge.close();
        expect(await result, isFalse);
        returned = Completer<bool>();
        final other = NovaWorldBridge(
          refreshToken: () async => '',
          sharePhoto: (_) async {},
          onLoaded: () {},
          onSummary: summary.update,
        );
        final next = other.open(
          launch(guest: true).boot(const WorldSave(), idToken: ''),
        );
        await fromGame('ready');
        refresh.complete('stale');
        await refreshing;
        expect(sent.map((m) => m['token']), ['first', '']);
        returned.complete(false);
        expect(await next, isFalse);
      },
    );

    test('only summaries reach the return screen; poses do not displace saved progress', () async {
      final result = open();
      await fromGame('ready');
      await fromGame('loaded');
      await fromGame('profile', {'name': 'Aira', 'level': 2});
      await fromGame('inventory', {
        'items': {'gold': 3},
      });
      await fromGame('achievement', {'level': 3});
      await fromGame('quest_reward', {
        'ids': ['quest'],
      });
      await fromGame('save', {
        'version': 2,
        'world': 'public',
        'online': false,
      });
      await fromGame('network', {'connected': true});
      await fromGame('pose', {'x': 2, 'z': -3});
      await fromGame('haptic', {'heavy': true});
      expect(haptics, ['heavy']);
      expect(
        summary.description,
        'Aira · Level 3 · 3 emas · 1 misi selesai · Aurelia · Daring',
      );
      expect(sent, hasLength(1));
      final failure = expectLater(
        result,
        throwsA(
          isA<PlatformException>().having(
            (e) => e.message,
            'message',
            'Penyimpanan penuh.',
          ),
        ),
      );
      await fromGame('error', {'message': 'Penyimpanan penuh.'});
      await failure;
    });

    test(
      'shares a JPEG over one MiB, but rejects malformed media without closing',
      () async {
        final result = open();
        await fromGame('ready');
        await fromGame('loaded');
        await fromGame('photo', {'jpeg': 'not a jpeg'});
        expect(photos, isEmpty);
        expect(sent.last['type'], 'status');
        final jpeg = Uint8List(1100000);
        jpeg.setAll(0, [255, 216]);
        jpeg.setAll(jpeg.length - 2, [255, 217]);
        await fromGame('photo', {'jpeg': base64Encode(jpeg)});
        expect(photos, [jpeg.length]);
        returned.complete(false);
        expect(await result, isFalse);
      },
    );
  });
}
