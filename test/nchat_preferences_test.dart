import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/ui/ui.dart' show AppColors;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/home/models/folders.dart';
import 'package:kumaanime/features/nchat/home/pages/message_requests_page.dart';
import 'package:kumaanime/features/nchat/repositories/conversation_cache.dart';
import 'package:kumaanime/features/nchat/home/models/search.dart';
import 'package:kumaanime/features/nchat/home/services/saved_messages.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/media/preferences.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_config.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance_look.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/repositories/settings_repository.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

class _Backend implements SettingsRepository {
  final events = StreamController<Map<String, SettingsRecord>>.broadcast(
    sync: true,
  );
  final revisions = <String, SettingsRecord>{};
  String? reject;
  Completer<void>? barrier;
  @override
  Stream<Map<String, SettingsRecord>> watch(String uid) => events.stream;
  @override
  Future<SettingsRecord> commit(
    String uid,
    String scope,
    SettingsDelta delta,
  ) async {
    await barrier?.future;
    if (reject case final code?)
      throw FirebaseException(plugin: 'nchat', code: code);
    final key = '$uid/$scope';
    final current = revisions[key] ?? SettingsRecord.empty;
    final next = SettingsRecord(
      current.revision + 1,
      delta.apply(current.values),
    );
    revisions[key] = next;
    return next;
  }
}

void main() {
  late Directory dir;
  late Box box;
  late _Backend server;
  late NChatSettings prefs;
  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nchat-preferences-');
    Hive.init(dir.path);
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    server = _Backend();
    prefs = NChatSettings(repository: server)..attach(box, 'first');
  });
  tearDown(() async {
    prefs.dispose();
    await server.events.close();
    await box.close();
    await dir.delete(recursive: true);
  });
  test('chat nameplates import a legacy opt-out once and respect other devices', () async {
    const key = 'showNameplatesInChat';
    await box.put('avatarDecorationPreferences', {'showInChat': false});
    prefs.detach();
    prefs.attach(box, 'first');
    await pumpEventQueue();
    expect(prefs.flag(key), isFalse);
    expect(server.revisions['first/account']!.values, {key: false});
    expect(await prefs.update({key: true}, room: 'room'), isFalse);
    expect(await prefs.update({key: 'true'}), isFalse);
    server.revisions['second/account'] = const SettingsRecord(2, {key: true});
    prefs.attach(box, 'second');
    await pumpEventQueue();
    expect(prefs.flag(key), isTrue);
    expect(server.revisions['second/account']!.values, {key: true});
    prefs.attach(box, 'first');
    expect(prefs.flag(key), isFalse);
    final changes = prefs.changes(key);
    final before = changes.value;
    const synced = SettingsRecord(3, {key: true});
    server.revisions['first/account'] = synced;
    server.events.add({'account': synced});
    expect(changes.value, greaterThan(before));
    expect(prefs.flag(key), isTrue);
    await prefs.reset([key]);
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.flag(key), isTrue);
    expect(prefs.overridden(key), isFalse);
    await box.put('avatarDecorationPreferences', {'version': 2, 'showInChat': false});
    prefs.attach(box, 'third');
    expect(prefs.flag(key), isTrue);
    expect(prefs.overridden(key), isFalse);
  });

  test('cosmetic controls migrate once, respect remote choices and remain account scoped', () async {
    await box.put('avatarDecorationPreferences', {
      'version': 2, 'showInChat': false, 'quality': 'balanced', 'motion': 'interaction',
    });
    server.revisions['next/account'] = const SettingsRecord(1, {'decorationMotion': 'profileOnly'});
    prefs.attach(box, 'next');
    await pumpEventQueue();
    expect(prefs.text('decorationMotion'), 'profileOnly');
    expect(prefs.flag('decorationChat'), isFalse);
    expect(prefs.text('decorationQuality'), 'balanced');
    expect(await prefs.update({'decorationQuality': 'other'}), isFalse);
    expect(await prefs.update({'decorationDataSaver': true}, room: 'chat'), isFalse);
    expect(await prefs.update({'decorationQuality': 'high', 'decorationReduceMotion': true}), isTrue);
    expect(server.revisions['next/account']!.values['decorationQuality'], 'high');
    server.events.add({'account': const SettingsRecord(5, {'decorationDataSaver': true})});
    expect(prefs.flag('decorationDataSaver'), isTrue);
    expect(prefs.flag('decorationReduceMotion'), isFalse);
  });

  test('performance mode stays on this device and only in this profile', () async {
    const key = 'performanceMode';
    expect(prefs.text(key), 'automatic');
    expect(await prefs.update({key: 'turbo'}), isFalse);
    expect(await prefs.update({key: 1}), isFalse);
    expect(await prefs.update({key: 'lite'}, room: 'dm'), isFalse);
    expect(await prefs.update({key: 'high'}), isTrue);
    expect(server.revisions, isEmpty);
    final remote = SettingsRecord.from(
      const SettingsRecord(1, {key: 'lite'}).encode(),
    );
    server.events.add({'account': remote});
    expect(prefs.text(key), 'high');
    expect(remote.values, isNot(contains(key)));
    prefs.detach();
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    prefs.attach(box, 'second');
    expect(prefs.text(key), 'automatic');
    prefs.attach(box, 'first');
    expect(prefs.text(key), 'high');
    expect(await prefs.reset([key]), isTrue);
    expect(prefs.text(key), 'automatic');
    expect(server.revisions, isEmpty);
  });

  test('local transfer settings preserve legacy quality without syncing gallery consent', () async {
    int quality(bool video) => MediaPreferences.resolveQuality(prefs, 'one', video: video);
    await prefs.update({'compressImages': false, 'videoUploadQuality': 2});
    expect(quality(false), 2);
    expect(quality(true), 1);
    await prefs.update({'videoUploadQuality': 1});
    expect(quality(true), 0);
    expect(await prefs.update({'photoTransferQuality': 3}), isFalse);
    expect(await prefs.update({'videoTransferQuality': -1}), isFalse);
    expect(await prefs.update({'saveToGallery': true}, room: 'one'), isFalse);
    final patch = {
      ...MediaPreferences.qualityPatch(1, video: false),
      ...MediaPreferences.qualityPatch(2, video: true),
      'stripMetadata': true,
      'saveToGallery': true,
    };
    expect(await prefs.update(patch), isTrue);
    expect(server.revisions, isEmpty);
    expect(SettingsRecord.from(SettingsRecord(1, patch).encode()).values, isEmpty);
    prefs.attach(box, 'second');
    expect(quality(false), 0);
    expect(quality(true), 0);
    expect(prefs.flag('saveToGallery'), isFalse);
    expect(prefs.flag('stripMetadata'), isFalse);
    prefs.attach(box, 'first');
    expect(quality(false), 1);
    expect(quality(true), 2);
    expect(prefs.flag('saveToGallery'), isTrue);
    expect(prefs.flag('stripMetadata'), isTrue);
    expect(prefs.flag('compressImages'), isTrue);
  });

  test('invalid offline input cannot leave a broken quiet-hour picker or privacy scope after restart', () async {
    server.reject = 'unavailable';
    expect(await prefs.update({'quietHours': true, 'quietStart': 1440}), isFalse);
    expect(await prefs.update({'lastSeenPrivacy': 'invalid'}), isFalse);
    expect(await prefs.update({'alwaysAllow': ['peer', 'peer']}), isFalse);
    expect(await prefs.update({'bubbleRadius': 99}, room: 'one'), isFalse);
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.flag('quietHours'), isFalse);
    expect(prefs.syncing, isFalse);
    expect(prefs.overridden('lastSeenPrivacy'), isFalse);
  });

  test('room mute and quiet hours use the current revision and local timezone after resume', () async {
    final offset = DateTime.now().timeZoneOffset.inMinutes;
    final stale = offset == 0 ? 60 : 0;
    await prefs.update({
      'muteUntil': -1,
      'quietHours': true,
      'quietStart': 100,
    }, room: 'one');
    await prefs.update({'timezoneOffset': stale}, room: 'one');
    expect(prefs.isMuted('one'), isTrue);
    expect(prefs.isMuted('two'), isFalse);
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.muted, {'one'});
    prefs.resume();
    await pumpEventQueue();
    expect(prefs.number('timezoneOffset', room: 'one'), offset);
    expect(prefs.overridden('timezoneOffset'), isFalse);
    server.events.add({
      'room_one': const SettingsRecord(10, {'muteUntil': 1}),
    });
    expect(prefs.isMuted('one'), isFalse);
    expect(prefs.muted, isEmpty);
    await prefs.update({'muteUntil': -1}, room: 'one');
    await prefs.reset(['muteUntil'], room: 'one');
    expect(prefs.isMuted('one'), isFalse);
    prefs.attach(box, 'second');
    expect(prefs.isMuted('one'), isFalse);
  });

  test('bookmarking a batch twice preserves saved references without sending or removing existing entries', () async {
    await prefs.update({
      'savedMessages': ['one/photo', 'other/item'],
    });
    Future<bool> save() => SavedMessages.addAll(
      settings: prefs,
      owner: 'first',
      room: 'one',
      messages: ['video', 'photo', 'video'],
    );
    expect(await save(), isTrue);
    expect(await save(), isTrue);
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.list('savedMessages'), [
      'one/video',
      'one/photo',
      'other/item',
    ]);
    prefs.attach(box, 'second');
    expect(await save(), isFalse);
    expect(prefs.list('savedMessages'), isEmpty);
  });

  test('request rollback restores the row; archive, pins and folder exclusions survive restart', () async {
    const incoming = Conversation(id: 'dm', participants: ['first', 'other'], lastSenderId: 'other');
    const team = Conversation(id: 'team', participants: ['first'], kind: 'group');
    const folder = NChatFolder(
      id: 'work', name: 'Work', conversationIds: ['dm'],
      excludedConversationIds: ['team'],
    );
    List<Conversation> visible() => pendingRequests(const [incoming], prefs, {});
    expect(visible(), [incoming]);
    expect(pendingRequests(const [incoming], prefs, {'other'}), isEmpty);
    server.reject = 'unavailable';
    expect(await prefs.update({'acceptedRequests': ['dm']}), isTrue);
    expect(prefs.waitingToSync, isTrue);
    expect(visible(), isEmpty);
    server.reject = 'permission-denied';
    prefs.resume();
    await pumpEventQueue();
    expect(prefs.syncRejected, isTrue);
    expect(visible(), [incoming]);
    server.reject = null;
    expect(await prefs.update({
      'archived': ['dm'],
      'pinned': ['a', 'dm', 'b'],
      'folders': [folder.toMap()],
      'folderTypes': ['work:group'],
    }), isTrue);
    expect(visible(), isEmpty);
    final order = reorderVisible(prefs.list('pinned'), ['a', 'b'], 1, 0);
    expect(await prefs.update({'pinned': order}), isTrue);
    server.reject = 'permission-denied';
    expect(await SavedMessages.addAll(
      settings: prefs, owner: 'first', room: 'dm', messages: ['msg'],
    ), isFalse);
    expect(prefs.list('savedMessages'), isEmpty);
    server.reject = null;
    expect(await SavedMessages.addAll(
      settings: prefs, owner: 'first', room: 'dm', messages: ['msg'],
    ), isTrue);
    prefs.detach();
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    prefs.attach(box, 'first');
    expect(visible(), isEmpty);
    expect(prefs.list('savedMessages'), ['dm/msg']);
    expect(prefs.list('pinned'), ['b', 'dm', 'a']);
    final restored = NChatFolder.fromMap((prefs.value('folders') as List).single);
    final rule = FolderRule(restored, prefs.list('folderTypes'));
    expect(rule.matches(incoming), isTrue);
    expect(rule.automatic(team), isTrue);
    expect(rule.matches(team), isFalse);
    expect(await prefs.update({'archived': <String>[]}), isTrue);
    expect(visible(), [incoming]);
    expect(await prefs.update({'acceptedRequests': ['dm']}), isTrue);
    expect(visible(), isEmpty);
    prefs.attach(box, 'second');
    for (final key in ['archived', 'pinned', 'folders', 'savedMessages', 'acceptedRequests']) {
      expect(prefs.value(key), isEmpty, reason: key);
    }
  });

  test('room reset inherits account; device photo and biometric preferences never leave device', () async {
    expect(
      await prefs.update({
        'fontSize': 18,
        'galleryPath': 'one.jpg',
        'highContrast': true,
      }),
      isTrue,
    );
    expect(
      await prefs.update({
        'fontSize': 20,
        'galleryPath': 'two.jpg',
      }, room: 'room'),
      isTrue,
    );
    expect(server.revisions['first/account']!.values, {'fontSize': 18});
    expect(server.revisions['first/room_room']!.values, {'fontSize': 20});
    expect(await prefs.update({'highContrast': false}, room: 'room'), isFalse);
    expect(await prefs.update({'appLock': true}), isFalse);
    prefs.detach();
    prefs.attach(box, 'second');
    expect(prefs.text('galleryPath', room: 'room'), isEmpty);
    expect(prefs.number('fontSize', room: 'room'), 0);
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.text('galleryPath', room: 'room'), 'two.jpg');
    expect(prefs.number('fontSize', room: 'room'), 20);
    await prefs.reset(['fontSize', 'galleryPath'], room: 'room');
    expect(prefs.number('fontSize', room: 'room'), 18);
    expect(prefs.text('galleryPath', room: 'room'), 'one.jpg');
  });
  test('offline account patch survives close and merges with a later revision from a second device', () async {
    server.reject = 'unavailable';
    await prefs.update({
      'favorites': ['r1'],
      'typing': false,
    });
    expect(prefs.syncing, isTrue);
    prefs.detach();
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    server.revisions['first/account'] = const SettingsRecord(7, {
      'favorites': ['r2'],
      'sound': false,
    });
    server.reject = null;
    prefs.attach(box, 'first');
    await pumpEventQueue();
    expect(prefs.list('favorites'), ['r1', 'r2']);
    expect(prefs.flag('sound'), isFalse);
    expect(prefs.flag('typing'), isFalse);
    expect(prefs.syncing, isFalse);
    server.events.add({
      'account': const SettingsRecord(1, {'typing': true}),
    });
    expect(prefs.flag('typing'), isFalse);
  });
  test('denied write rolls back locally and after restart; stale ACK cannot change the new owner', () async {
    await prefs.update({'muteUntil': -1}, room: 'test');
    server.reject = 'permission-denied';
    expect(await prefs.update({'muteUntil': null}, room: 'test'), isFalse);
    expect(prefs.muted, contains('test'));
    server.reject = null;
    final gate = server.barrier = Completer<void>();
    final pending = prefs.update({'quickReaction': 'X'});
    expect(prefs.text('quickReaction'), 'X');
    prefs.detach();
    prefs.attach(box, 'second');
    gate.complete();
    await pending;
    expect(prefs.muted, isEmpty);
    expect(prefs.text('quickReaction'), isNot('X'));
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.muted, contains('test'));
    await pumpEventQueue();
  });
  test('offline wallpaper denial restores the previous device photo after restart without undoing later local edits', () async {
    await prefs.update({'wallpaper': 'gallery', 'galleryPath': 'old.jpg'});
    server.reject = 'unavailable';
    expect(await prefs.update({'wallpaper': 'waves', 'galleryPath': null}), isTrue);
    expect(prefs.waitingToSync, isTrue);
    expect(prefs.text('galleryPath'), isEmpty);
    expect(await prefs.update({'animateStickers': false}), isTrue);
    prefs.detach();
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    server.reject = 'permission-denied';
    prefs.attach(box, 'first');
    await pumpEventQueue();
    expect(prefs.syncError, isA<FirebaseException>());
    expect(prefs.syncing, isFalse);
    expect(prefs.text('wallpaper'), 'gallery');
    expect(prefs.text('galleryPath'), 'old.jpg');
    expect(prefs.flag('animateStickers'), isFalse);
    expect(server.revisions['first/account']!.values, {'wallpaper': 'gallery'});
    prefs.detach();
    prefs.attach(box, 'first');
    expect(prefs.text('galleryPath'), 'old.jpg');
    prefs.attach(box, 'second');
    expect(prefs.text('galleryPath'), isEmpty);
    expect(prefs.flag('animateStickers'), isTrue);
  });

  test('offline bubble edits merge with another device’s wallpaper and render after a cold restart', () async {
    String encode(Map<String, Object> values) => AppearanceConfig.encode(values);
    const base = {'style': 'compact', 'padding': 8, 'direction': 40};
    await prefs.update({'appearance': encode(base), 'wallpaper': 'gradient'});
    server.reject = 'unavailable';
    await prefs.update({
      'appearance': encode({...base, 'style': 'rounded', 'padding': 15, 'tail': false}),
      'bubbleRadius': 24,
    });
    server.revisions['first/account'] = SettingsRecord(2, {
      'appearance': encode({...base, 'direction': 120, 'start': 0xffabcdef}),
      'wallpaper': 'gradient',
    });
    prefs.detach();
    await box.close();
    box = await Hive.openBox(HiveBox.kumaanime.boxName);
    server.reject = null;
    prefs.attach(box, 'first');
    await pumpEventQueue();
    final look = NChatLook({
      ...AppearanceConfig.decode(prefs.text('appearance')),
      'bubbleRadius': prefs.number('bubbleRadius'),
      'wallpaper': prefs.text('wallpaper'),
    }, AppColors.light);
    expect(look.paperId, 'gradient');
    expect(look.paper<int>('direction'), 120);
    expect(look.paper<int>('start'), 0xffabcdef);
    expect(look.radius, 24);
    expect(look.padding, 15);
    expect(look.showTail, isFalse);
    expect(prefs.syncing, isFalse);
  });

  test('a newer explicit privacy denial takes precedence over a stale trust exception', () async {
    server.reject = 'unavailable';
    await prefs.update({'alwaysAllow': ['bruno'], 'neverAllow': <String>[]});
    server.revisions['first/account'] = const SettingsRecord(2, {
      'neverAllow': ['bruno'],
      'alwaysAllow': ['cora'],
    });
    server.reject = null;
    prefs.resume();
    await pumpEventQueue();
    expect(prefs.list('neverAllow'), ['bruno']);
    expect(prefs.list('alwaysAllow'), ['cora']);
    expect(prefs.syncing, isFalse);
  });

  test('a failed subscription retains valid settings and can rejoin the account stream', () async {
    await prefs.update({'showOnline': false});
    server.events.addError(FirebaseException(plugin: 'nova_store', code: 'permission-denied'));
    expect(prefs.flag('showOnline'), isFalse);
    expect(prefs.canRetry, isTrue);
    prefs.resume();
    server.events.add({'account': const SettingsRecord(2, {'showOnline': true})});
    expect(prefs.flag('showOnline'), isTrue);
    expect(prefs.syncError, isNull);
  });

  test('an overlapping save cannot report success while a rejected room write is outstanding', () async {
    final gate = server.barrier = Completer<void>();
    server.reject = 'permission-denied';
    final mute = prefs.update({'muteUntil': -1}, room: 'first-room');
    await box.flush();
    await pumpEventQueue();
    final sound = prefs.update({'sound': false}, room: 'first-room');
    await box.flush();
    await pumpEventQueue();
    gate.complete();
    expect(await Future.wait([mute, sound]), [false, false]);
    expect(prefs.isMuted('first-room'), isFalse);
    expect(prefs.flag('sound', room: 'first-room'), isTrue);
    expect(prefs.syncing, isFalse);
  });

  test('simultaneous remote removals win over stale pin reorder, without losing new entries', () {
    final change = SettingsDelta({}).plus(
      {
        'pinned': ['second', 'first', 'third'],
        'callHistoryReadThrough': 29,
      },
      {
        'pinned': ['first', 'second'],
      },
      migration: false,
    );
    expect(
      change.apply({
        'pinned': ['first', 'other'],
        'callHistoryReadThrough': 38,
      }),
      {
        'pinned': ['first', 'third', 'other'],
        'callHistoryReadThrough': 38,
      },
    );
  });
  test(
    'legacy import does not overwrite device B or resurrect a reset',
    () async {
      server.revisions['first/account'] = const SettingsRecord(2, {
        'typing': false,
        'pinned': ['new'],
      });
      await prefs.migrate({
        'typing': true,
        'pinned': ['old'],
      });
      await pumpEventQueue();
      expect(prefs.list('pinned'), ['new']);
      expect(prefs.flag('typing'), isFalse);
      await prefs.reset(['pinned']);
      prefs.detach();
      prefs.attach(box, 'first');
      await prefs.migrate({
        'pinned': ['old'],
      });
      expect(prefs.list('pinned'), isEmpty);
    },
  );
  test('large account cache replaces removed rooms but retains another account and filters private media', () async {
    final cache = ConversationCache();
    final index = HomeSearchIndex();
    const other = Conversation(id: 'old', participants: ['second', 'you']);
    await cache.write('second', [other], full: true);
    final rows = [
      for (var i = 0; i < 2100; i++)
        Conversation(
          id: 'r$i',
          participants: const ['first', 'you'],
          name: 'Reader $i',
        ),
    ];
    await cache.write('first', rows, full: true);
    await cache.write(
      'first',
      [
        const Conversation(
          id: 'r8',
          participants: ['first', 'you'],
          name: 'Renamed',
        ),
      ],
      removed: ['r7'],
    );
    final restored = cache.read(box, 'first');
    for (final row in restored) {
      index.addRoom(row, 'first', null, '');
    }
    expect(index.matches('r2099', 'reader 2099'), isTrue);
    expect(index.matches('r8', 'renamed'), isTrue);
    expect(index.matches('r7', 'reader'), isFalse);
    expect(cache.read(box, 'second').single.id, 'old');
    final messages = [
      for (var i = 0; i < 3100; i++)
        ChatMessage(
          id: 'm$i',
          senderId: 'you',
          type: MessageType.file,
          text: 'Document $i',
          mediaUrl: 'https://example.org/$i.pdf',
          hiddenFor: i.isOdd ? const ['first'] : const [],
        ),
    ];
    index.addMessages(rows.first, 'first', messages);
    expect(
      index
          .search(HomeSearchTab.files, 'document 3098', null)
          .single
          .message
          .id,
      'm3098',
    );
    expect(index.search(HomeSearchTab.files, 'document 3099', null), isEmpty);
    final docs = sharedAttachments(
      messages,
      SpaceMediaTab.files,
      'first',
      null,
    );
    expect(docs.map((item) => item.message.id), [
      for (var i = 0; i < 3100; i += 2) 'm$i',
    ]);
  });
}
