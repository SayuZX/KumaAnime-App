import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/settings/storage/cache.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/inventory.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

void main() {
  group('Scoped NChat storage', () {
    late Directory root;
    late Box box;
    late ChatCache alice;
    late ChatCache bob;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('nchat-managed-');
      Hive.init(root.path);
      box = await Hive.openBox('downloads');
      alice = ChatCache('alice', root, box);
      bob = ChatCache('bob', root, box);
      await alice.prepare();
      await bob.prepare();
    });

    tearDown(() async {
      await box.close();
      await root.delete(recursive: true);
    });

    Future<CacheRecord> download(
      ChatCache cache,
      String room,
      String id,
      List<int> bytes, {
      bool partial = false,
    }) async {
      final record = CacheRecord(
        room: room,
        id: cacheDigest(id),
        extension: 'png',
        name: 'file.png',
        category: CacheCategory.images,
      );
      await cache.register(record, null);
      await cache.file(record, partial: partial).writeAsBytes(bytes);
      return record;
    }

    test('clear measured copies only, preserving room history, drafts, other accounts and uploads', () async {
      await box.putAll({
        'chat_cache_one:alice': [
          {'id': 'abc', 'text': 'Offline'},
        ],
        'chatDrafts:alice': {'one': 'Do not remove'},
        'nchat_settings_v1:alice': {'pending': true},
      });
      final a = await download(alice, 'one', 'first', [1, 2, 3]);
      final b = await download(bob, 'one', 'first', [42]);
      final c = await download(alice, 'two', 'other', [9]);
      await download(alice, 'one', 'unfinished', [7, 8], partial: true);
      final upload = await File('${alice.directory.path}/draft.part')
          .writeAsString('unsent');
      final files = await alice.scan(room: 'one');
      expect(fileBytes(files), 5);
      expect(
        files
            .singleWhere((item) => item.category == CacheCategory.temporary)
            .size,
        2,
      );
      for (final f in files) {
        expect(await alice.remove(f, allowed: () => true), isTrue);
      }
      expect(await alice.file(a).exists(), isFalse);
      expect(await bob.file(b).readAsBytes(), [42]);
      expect(await alice.file(c).readAsBytes(), [9]);
      expect(await upload.readAsString(), 'unsent');
      expect(box.get('chatDrafts:alice')['one'], 'Do not remove');
      expect(box.get('chat_cache_one:alice').first['text'], 'Offline');
      expect(box.get('nchat_settings_v1:alice')['pending'], isTrue);
    });

    test('a previous account scan cannot delete an identical file in the active namespace', () async {
      final guest = ChatCache('alice', root, box, guest: true);
      await guest.prepare();
      final date = DateTime.utc(2026, 1, 1);
      for (final cache in [alice, bob, guest]) {
        final record = await download(cache, 'support_alice', 'same', [42]);
        await cache.file(record).setLastModified(date);
      }
      final measured = (await alice.scan()).single;
      for (final cache in [guest, bob]) {
        expect(await cache.remove(measured, allowed: () => true), isFalse);
        expect(await cache.file(measured.record).readAsBytes(), [42]);
      }
      await alice.register(measured.record, 'new-version');
      expect(await alice.remove(measured, allowed: () => true), isFalse);
      expect(await alice.file(measured.record).readAsBytes(), [42]);
    });

    test('an untrusted index cannot authorize deletion outside the download namespace', () async {
      final record = await download(alice, 'one', 'forged', [1]);
      final index = '${alice.prefix}${record.id}';
      final measured = (await alice.scan()).single;
      await box.put(index, {...record.toMap(null), 'extension': '../draft'});
      expect(await alice.scan(), isEmpty);
      expect(await alice.remove(measured, allowed: () => true), isFalse);
      await box.put(index, {...record.toMap(null), 'category': 'database'});
      expect(await alice.remove(measured, allowed: () => true), isFalse);
      expect(await alice.file(record).readAsBytes(), [1]);
    });

    test('linking a guest account with the same UID does not expose or erase its member files', () async {
      final guest = ChatCache('alice', root, box, guest: true);
      await guest.prepare();
      final memberCopy = await download(alice, 'support_alice', 'same', [1]);
      expect(await guest.scan(), isEmpty);
      await download(guest, 'support_alice', 'same', [2, 3]);
      final copy = (await guest.scan()).single;
      expect(copy.size, 2);
      expect(await guest.remove(copy, allowed: () => true), isTrue);
      expect(await alice.file(memberCopy).readAsBytes(), [1]);
      expect(alice.get(memberCopy.id), isNotNull);
    });
    test(
      'OS eviction removes only the matching inactive account index',
      () async {
        final a = await download(alice, 'one', 'evicted', [1]);
        final b = await download(bob, 'one', 'evicted', [2]);
        await alice.file(a).delete();
        await alice.forgetEvicted(await alice.scan(), (_) => false);
        expect(alice.get(a.id), isNotNull);
        await alice.forgetEvicted(await alice.scan(), (_) => true);
        expect(alice.get(a.id), isNull);
        expect(bob.get(b.id), isNotNull);
      },
    );
    test(
      'stale size estimates and session changes cannot delete a replacement',
      () async {
        final record = await download(alice, 'room', 'one', [1]);
        final old = (await alice.scan()).single;
        expect(await alice.remove(old, allowed: () => false), isFalse);
        await alice.file(record).writeAsBytes([3, 2, 1]);
        expect(await alice.remove(old, allowed: () => true), isFalse);
        expect(await alice.file(record).readAsBytes(), [3, 2, 1]);
      },
    );

    test('duplicate removal leaves newest identical content, not merely equal-length files', () async {
      final original = await download(alice, 'one', 'old', [1, 2, 3]);
      await alice.file(original).setLastModified(DateTime.utc(2020));
      await download(alice, 'one', 'different', [1, 2, 4]);
      await download(alice, 'two', 'new', [1, 2, 3]);
      expect(await alice.duplicates(await alice.scan(room: 'one')), isEmpty);
      final duplicates = await alice.duplicates(await alice.scan());
      expect(duplicates.single.record.id, original.id);
    });

    test('auto cleanup honors per-room retention, active files and oldest-first cap', () async {
      final now = DateTime.utc(2026, 6, 9);
      Future<CacheRecord> aged(String room, int age) async {
        final r = await download(alice, room, room, [1, 2, 3]);
        await alice.file(r).setLastModified(now.subtract(Duration(days: age)));
        return r;
      }

      final active = await aged('active', 80);
      await aged('keep', 50);
      await aged('expired', 10);
      await aged('recent', 1);
      final files = await alice.scan();
      List<String> plan(int cap) => cleanupPlan(
        files,
        limit: cap,
        now: now,
        days: (room) => room == 'keep' ? 0 : 7,
        active: (id) => id == active.id,
      ).map((item) => item.record.room).toList();
      expect(plan(0), ['expired']);
      expect(plan(6), ['expired', 'keep']);
    });
  });

  test('anonymous media is limited to the exact support conversation for that guest', () {
    expect(guestSupportRoom('guest12', 'support_guest12'), isTrue);
    expect(guestSupportRoom('guest12', 'support_guest123'), isFalse);
    expect(guestSupportRoom('guest12', 'guest12_peer'), isFalse);
    expect(guestSupportRoom('', 'support_'), isFalse);
  });
  test('account-qualified inbox and message keys cannot cross accounts', () {
    final digest = cacheDigest('r1');
    expect(
      roomForKey('chat_index:alex:$digest', 'alex', row: {'id': 'r1'}),
      'r1',
    );
    expect(
      roomForKey('chat_index:alex:$digest', 'alex', row: {'id': 'r2'}),
      isNull,
    );
    expect(
      roomForKey('chat_index:alex2:$digest', 'alex', row: {'id': 'r1'}),
      isNull,
    );
    expect(roomForKey('boardRead:alex:r1', 'alex'), 'r1');
    expect(roomForKey('chat_cache_dm:123:alex', 'alex'), 'dm:123');
    expect(roomForKey('chat_cache_dm:alex2', 'alex'), isNull);
    expect(roomForKey('chatDrafts:alex', 'alex'), isNull);
    expect(roomForKey('chat_cache_:alex', 'alex'), isNull);
  });

  test('calendar totals persist; account totals survive the 30-day window', () {
    final stats = TrafficLedger();
    final now = DateTime(2026, 1, 2);
    for (final age in [31, 7, 6, 0]) {
      stats.add(
        DateTime(now.year, now.month, now.day - age),
        NChatNetwork.wifi,
        TrafficKind.video,
        up: 3,
        down: 7,
        background: age > 0,
      );
    }
    final back = TrafficLedger(stats.snapshot());
    expect(back.totals(now, days: 1)['video'], 10);
    expect(back.totals(now, days: 7)['down'], 14);
    expect(back.totals(now, days: 30)['wifi'], 30);
    expect(back.totals(now)['background'], 30);
    expect(back.totals(now)['up'], 12);
  });

  test('only scoped chat traffic is counted; unrelated and mixed writes are excluded', () {
    expect(isNChatPayload({'path': 'chats/r/messages'}), isTrue);
    expect(isNChatPayload({'path': 'users/a/nchatSettings/account'}), isTrue);
    expect(isNChatPayload({'path': 'users/a'}), isFalse);
    expect(
      isNChatPayload({
        'writes': [
          {'path': 'chats/r'},
          {'path': 'stars/x'},
        ],
      }),
      isFalse,
    );
    expect(
      isNChatPayload({
        'writes': [
          {'path': 'calls/room'},
        ],
        'reads': [
          {'path': 'chats/r'},
        ],
      }),
      isTrue,
    );
    const text = 'é界\u{1D11E}\uD811';
    expect(frameBytes(text), utf8.encode(text).length);
  });

  test('automatic transfers fail closed on ambiguous mobile and respect saver overrides', () {
    bool allow(
      NChatNetwork network, {
      bool roaming = false,
      bool saver = false,
      bool low = false,
      bool thumb = false,
    }) => autoDownloadAllowed(
      network,
      wifi: true,
      mobile: true,
      roaming: roaming,
      saver: saver,
      lowBandwidth: low,
      thumbnail: thumb,
    );
    expect(allow(NChatNetwork.mobile), isTrue);
    expect(allow(NChatNetwork.mobile, saver: true), isFalse);
    expect(allow(NChatNetwork.cellular), isFalse);
    expect(allow(NChatNetwork.cellular, roaming: true), isTrue);
    expect(allow(NChatNetwork.unknown, roaming: true), isFalse);
    expect(allow(NChatNetwork.wifi, low: true), isFalse);
    expect(allow(NChatNetwork.wifi, low: true, thumb: true), isTrue);
  });

  test(
    'signed attachments are not rewritten and CDN videos request images only',
    () {
      ChatMessage video(String url) => ChatMessage(
        id: 'm',
        senderId: 'u',
        type: MessageType.video,
        mediaUrl: url,
      );
      const url = 'https://res.cloudinary.com/demo/video/upload/v1/demo.mp4';
      expect(thumbnailUri(video('$url?token=abc'), 240), isNull);
      expect(
        thumbnailUri(video(url), 240)?.path,
        '/demo/video/upload/w_240,so_0/v1/demo.jpg',
      );
      expect(mediaUri('file:///tmp/doc'), isNull);
      expect(mediaUri('https://127.0.0.1/img.jpg'), isNull);
      expect(mediaUri('https://user@cdn.example.com/img.jpg'), isNull);
      expect(
        mediaCategory(
          const ChatMessage(
            id: 'a',
            senderId: 'u',
            type: MessageType.audio,
            extras: {'subtype': 'voice'},
          ),
        ),
        CacheCategory.voice,
      );
    },
  );
}
