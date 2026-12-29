import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/services/nova_world_cloud.dart';
import 'package:kumaanime/core/services/nova_world_store.dart';
import 'package:kumaanime/features/game/game.dart';
import 'package:kumaanime/game/nova_world_session.dart';

void main() {
  const device = WorldSave(payload: 'old', revision: 4, dirty: true);
  const acknowledged = WorldSave(revision: 5);
  const other = WorldSave(payload: 'second device', revision: 5);

  test('a linked guest, local guest and signed-in slot never alias', () {
    expect({
      worldOwner(null, guest: true),
      worldOwner('same', guest: true),
      worldOwner('same', guest: false),
      worldOwner('guest:same', guest: false),
    }, hasLength(4));
    expect(() => worldOwner(null, guest: false), throwsArgumentError);
  });

  test(
    'a final local save during an upload retains its own pending revision',
    () {
      final later = device.checkpoint('final', 123);
      final result = later.reconcile(
        sent: device,
        remote: acknowledged,
        playing: true,
      )!;
      expect(result.payload, 'final');
      expect(result.savedAt, 123);
      expect(result.revision, 5);
      expect(result.dirty, isTrue);
      final uploaded = result.reconcile(
        sent: result,
        remote: const WorldSave(revision: 6),
        playing: false,
      )!;
      expect(uploaded.payload, 'final');
      expect(uploaded.dirty, isFalse);
    },
  );

  test('another device cannot overwrite offline play or a running game', () {
    const clean = WorldSave(payload: 'old', revision: 4);
    expect(
      device.reconcile(sent: device, remote: other, playing: false),
      isNull,
    );
    expect(clean.reconcile(sent: clean, remote: other, playing: true), isNull);
    expect(clean.reconcile(sent: clean, remote: other, playing: false), other);
    expect(
      const WorldSave().reconcile(
        sent: const WorldSave(),
        remote: other,
        playing: false,
      ),
      other,
    );
    expect(
      () => clean.reconcile(
        sent: clean,
        remote: const WorldSave(revision: 3),
        playing: false,
      ),
      throwsFormatException,
    );
  });

  test(
    'a lost acknowledgment does not prompt for an identical remote save',
    () {
      const same = WorldSave(payload: 'old', revision: 5, savedAt: 120);
      expect(
        device.reconcile(sent: device, remote: same, playing: false),
        same,
      );
      final later = device.checkpoint('later', 130);
      final result = later.reconcile(
        sent: device,
        remote: same,
        playing: true,
      )!;
      expect(result.payload, 'later');
      expect(result.revision, 5);
      expect(result.dirty, isTrue);
    },
  );

  test('invalid or oversize cloud data cannot replace a playable save', () {
    final oversized = jsonEncode({
      'version': 1,
      'progress': {'player': {}},
      'name': '雪' * (worldSaveBytes ~/ 2),
    });
    expect(() => decodeWorldSave(oversized), throwsFormatException);
    expect(
      () => decodeWorldSave('{"version":2,"progress":{"player":{}}}'),
      throwsFormatException,
    );
    expect(
      () => decodeWorldSave('{"version":1,"progress":{}}'),
      throwsFormatException,
    );
  });

  test(
    'wire calendar is bounded and peer details never enter a leaderboard',
    () {
      final clock = {
        'start': 0,
        'end': const Duration(days: 30).inMilliseconds,
        'now': 100,
        'seasonId': 'nova-0',
        'theme': 'amber',
        'premium': false,
        'uid': 'private',
      };
      final reply = {
        'revision': 0,
        'savedAt': 0,
        'name': 'Luma ABCDEF',
        'calendar': clock,
        'board': [
          {'name': 'Luma FEDCBA', 'score': 200, 'uid': 'private'},
          {'name': 'Luma ABCDEF', 'score': -1},
        ],
      };
      final sync = WorldSync.parse(reply, const WorldSave());
      expect(sync.online['board'], [
        {'name': 'Luma FEDCBA', 'score': 200},
      ]);
      expect(sync.online['calendar'], isNot(contains('uid')));
      clock['now'] = clock['end']!;
      expect(
        () => WorldSync.parse(reply, const WorldSave()),
        throwsFormatException,
      );
      clock['end'] = const Duration(days: 61).inMilliseconds;
      expect(
        () => WorldSync.parse(reply, const WorldSave()),
        throwsFormatException,
      );
    },
  );

  test(
    'peer packets are fresh, bounded, unique and strip private attributes',
    () {
      const now = 10000;
      const peer = {
        'id': 'a00000000000000000000000',
        'name': 'Luma A00000',
        'coat': 2,
        'motion': 'climb',
        'x': 10,
        'y': 3.2,
        'z': -2,
        'facing': 0.3,
        'action': 2,
        'at': now,
        'ticket': 'private',
      };
      final peers = worldPeers([
        {...peer, 'at': now - 8000},
        {...peer, 'at': now + 1},
        {...peer, 'x': double.infinity},
        {...peer, 'coat': 4},
        {...peer, 'action': -1},
        {...peer, 'motion': 'unknown'},
        peer,
        peer,
      ], now);
      expect(worldPose({...peer, 'x': -264, 'z': 264})?['x'], -264);
      expect(worldPose({...peer, 'z': -265}), isNull);
      expect(worldPose({...peer, 'x': 265}), isNull);
      expect(peers, hasLength(1));
      expect(peers.single['action'], 2);
      expect(peers.single, isNot(contains('ticket')));
      for (final motion in ['jog', 'dash', 'glide', 'land']) {
        expect(
          worldPeers([
            {...peer, 'motion': motion},
          ], now).single['motion'],
          motion,
        );
      }
      expect(worldPeers([peer], now + 8000), isEmpty);
      expect(worldGuild('  irIS-2 '), 'IRIS-2');
      expect(worldGuild('../else'), isNull);
      expect(worldGuild(''), '');
    },
  );

  test('photo export rejects a truncated image and oversized attachments', () {
    final jpeg = base64Decode('/9j/4AAQSkZJRgAB/9k=');
    expect(decodeWorldPhoto(base64Encode(jpeg)), jpeg);
    expect(
      () => decodeWorldPhoto(base64Encode(jpeg.sublist(0, jpeg.length - 1))),
      throwsFormatException,
    );
    expect(
      () => decodeWorldPhoto('a' * (worldPhotoMaxChars + 1)),
      throwsFormatException,
    );
    expect(() => decodeWorldPhoto('not a JPEG'), throwsFormatException);
  });

  testWidgets(
    'cold startup can span several intervals but a stalled stage expires',
    (tester) async {
      var failures = 0;
      final boot = WorldBootWatch(() => failures++)..setForeground(true);
      await tester.pump(const Duration(seconds: 30));
      expect(boot.advance(23), isTrue);
      await tester.pump(const Duration(seconds: 30));
      expect(boot.advance(72), isTrue);
      expect(failures, 0);
      await tester.pump(const Duration(seconds: 39));
      expect(boot.advance(23), isFalse);
      expect(boot.advance(72), isFalse);
      expect(boot.advance(100), isFalse);
      expect(boot.fraction, .72);
      await tester.pump(const Duration(seconds: 1));
      expect(failures, 1);
      boot.dispose();
    },
  );

  testWidgets('background, exit and retry cannot inherit an old boot timeout', (
    tester,
  ) async {
    var failures = 0;
    final boot = WorldBootWatch(() => failures++)..setForeground(true);
    await tester.pump(const Duration(seconds: 35));
    boot.setForeground(false);
    boot.advance(72);
    await tester.pump(const Duration(minutes: 2));
    boot.setForeground(true);
    await tester.pump(const Duration(seconds: 25));
    boot.dispose();
    final retry = WorldBootWatch(() => failures++)..setForeground(true);
    await tester.pump(const Duration(seconds: 20));
    expect(failures, 0);
    expect(retry.advance(5), isTrue);
    await tester.pump(const Duration(seconds: 39));
    expect(failures, 0);
    retry.dispose();
    await tester.pump(const Duration(minutes: 1));
    expect(failures, 0);
  });

  test('the bridge only permits the local bundled page on mobile', () {
    const asset = '/flutter_assets/assets/nova_world/index.html';
    const linked = bool.fromEnvironment('KUMA_PACKED_ASSETS') ||
        (String.fromEnvironment('NOVA_CDN_BASE_URL') != '' &&
            String.fromEnvironment('NOVA_WORLD_SHA256') != '');
    const offline = 'https://nova-world.invalid/index.html';
    expect(worldAssetUrl(offline), linked);
    expect(worldAssetUrl('$offline?remote=1'), isFalse);
    expect(worldAssetUrl('https://nova-world.invalid/other.html'), isFalse);
    expect(worldAssetUrl('file:///android_asset$asset'), !linked);
    expect(worldAssetUrl('file:///Frameworks/App.framework$asset'), !linked);
    expect(worldAssetUrl('file://other$asset'), isFalse);
    expect(worldAssetUrl('https://example.org$asset'), isFalse);
    expect(worldAssetUrl('file:///android_asset$asset?remote=1'), isFalse);
    expect(worldAssetUrl('file:///android_asset/assets/other.html'), isFalse);
  });
}
