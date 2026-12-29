import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/startup/controllers/notification_router.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/notifications/notification_actions.dart';
import 'package:kumaanime/core/notifications/notification_delivery.dart';
import 'package:kumaanime/core/notifications/notification_policy.dart';

void main() {
  test('notification jump rejects revoked membership, deletions and history at the clear boundary', () {
    final cutoff = DateTime.utc(2026, 1, 1);
    final room = Conversation(
      id: 'one',
      participants: const ['me'],
      clearedAt: {'me': cutoff},
    );
    final fresh = ChatMessage(
      id: 'new',
      senderId: 'peer',
      createdAt: cutoff.add(const Duration(seconds: 1)),
    );
    expect(notificationMessageVisible(room, 'me', fresh), isTrue);
    expect(notificationMessageVisible(room, 'other', fresh), isFalse);
    expect(notificationMessageVisible(room, 'me', null), isFalse);
    expect(
      notificationMessageVisible(
        room,
        'me',
        ChatMessage(id: 'old', senderId: 'peer', createdAt: cutoff),
      ),
      isFalse,
    );
    expect(
      notificationMessageVisible(
        room,
        'me',
        ChatMessage(
          id: 'missing',
          senderId: 'peer',
          deleted: true,
          createdAt: fresh.createdAt,
        ),
      ),
      isFalse,
    );
  });

  for (final kind in ['callReminder', 'missedCall']) {
    test(
      '$kind respects the room mute and call type without requiring a chat message',
      () async {
        final dir = await Directory.systemTemp.createTemp('nchat-reminders-');
        final box = await Hive.openBox('reminders', path: dir.path);
        final settings = NChatSettings.instance;
        addTearDown(() async {
          settings.detach();
          await box.close();
          await dir.delete(recursive: true);
        });
        settings.attach(box, null);
        final reminder = {
          'kind': kind,
          'conversationId': 'group',
          'callType': 'video',
          'recipientUid': 'me',
          'updateId': 'once',
        };
        await settings.update({
          'mentionsOnly': true,
          'videoCallNotifications': false,
        }, room: 'group');
        expect(allowActivity(reminder), isFalse);
        expect(allowActivity({...reminder, 'callType': 'voice'}), isTrue);
        await settings.update({
          'videoCallNotifications': true,
          'muteUntil': -1,
        }, room: 'group');
        expect(allowActivity(reminder), isFalse);
        await settings.reset(['muteUntil'], room: 'group');
        expect(allowActivity(actionPayload(reminder)), isTrue);
      },
    );
  }

  test('room and category filters still apply after restart; a room cannot disclose global previews', () async {
    final dir = await Directory.systemTemp.createTemp('nchat-alert-settings-');
    var box = await Hive.openBox('alerts', path: dir.path);
    final settings = NChatSettings.instance;
    addTearDown(() async {
      settings.detach();
      await box.close();
      await dir.delete(recursive: true);
    });
    settings.attach(box, null);
    final group = {
      'kind': 'message', 'event': 'mention', 'senderId': 'other',
      'conversationId': 'room', 'conversationKind': 'group',
    };
    await settings.update({
      'groupNotifications': false, 'messagePreview': false,
      'contentReleaseNotifications': false, 'inAppSounds': false,
    });
    await settings.update({
      'notifications': true, 'chatPreview': true, 'vibration': false,
    }, room: 'room');
    settings.detach();
    await box.close();
    box = await Hive.openBox('alerts', path: dir.path);
    settings.attach(box, null);
    expect(allowActivity(group), isTrue);
    expect(allowActivity({...group, 'conversationId': 'other'}), isFalse);
    expect(allowActivity({'kind': 'contentRelease'}), isFalse);
    final policy = foregroundPolicy({...group, 'body': 'hidden'}, 'me');
    expect(policy['body'], isEmpty);
    expect(policy['vibration'], 'false');
    expect(policy['sound'], 'false');
    await settings.update({'inAppSounds': true, 'neverAllow': ['other']});
    expect(allowActivity(group), isFalse);
    final restricted = foregroundPolicy({...group, 'sound': 'false', 'badgeEnabled': 'false'}, 'me');
    expect(restricted['sound'], 'false');
    expect(restricted['badgeEnabled'], 'false');
    await settings.reset(['neverAllow']);
    expect(allowActivity(group), isTrue);
    await settings.update({'notifyMentions': false}, room: 'room');
    expect(allowActivity(group), isFalse);
    await settings.reset(['notifications', 'notifyMentions'], room: 'room');
    expect(allowActivity(group), isFalse);
  });

  test('quick read cannot acknowledge a different or newer message', () {
    final data = {
      'lastMessageId': 'm2',
      'lastMessageAt': Timestamp.fromMillisecondsSinceEpoch(13),
      'participants': ['owner', 'peer'],
    };
    expect(receiptMatches(data, 'owner', 'm2', 13), isTrue);
    expect(receiptMatches(data, 'owner', 'm1', 13), isFalse);
    expect(receiptMatches(data, 'owner', 'm2', 12), isFalse);
    expect(receiptMatches(data, 'outsider', 'm2', 13), isFalse);
  });

  test('replayed inline reply is idempotent but distinct event or owner is independent', () {
    final key = notificationReplyId('me', 'group', 'm1', 'yes');
    expect(notificationReplyId('me', 'group', 'm1', 'yes'), key);
    expect(notificationReplyId('me', 'group', 'm2', 'yes'), isNot(key));
    expect(notificationReplyId('sibling', 'group', 'm1', 'yes'), isNot(key));
  });

  test('local action payload retains routing but never carries preview media or text', () {
    final clean = actionPayload({
      'kind': 'message',
      'recipientUid': 'owner',
      'conversationId': 'group',
      'body': 'private',
      'title': 'name',
      'senderAvatar': 'https://example.com/photo',
      'text': 'reply',
    });
    expect(clean, {
      'kind': 'message',
      'recipientUid': 'owner',
      'conversationId': 'group',
    });
    for (final id in [null, '', '.', '..', 'nested/path']) {
      expect(validNotificationId(id), isFalse);
    }
  });

  test(
    'quiet hours cross midnight and stop exactly on the selected minute',
    () {
      expect(quietAt(1330, 1320, 420), isTrue);
      expect(quietAt(419, 1320, 420), isTrue);
      expect(quietAt(420, 1320, 420), isFalse);
      expect(quietAt(719, 720, 900), isFalse);
      expect(quietAt(720, 720, 900), isTrue);
    },
  );

  test('a clear arriving first suppresses delayed equal-time deliveries and duplicate clears after restart', () async {
    final dir = await Directory.systemTemp.createTemp('nchat-first-read-');
    addTearDown(() => dir.delete(recursive: true));
    final log = <String>[];
    Future<bool> event(String id, int at, {bool clear = false}) =>
        NotificationDelivery(dir).receive('me', 'room', id, at, () async {
          log.add(id);
        }, clear: clear);
    await event('read', 100, clear: true);
    await event('read', 100, clear: true);
    await event('late', 100);
    await event('second', 101);
    await event('third', 101);
    await event('read again', 100, clear: true);
    expect(log, ['read', 'second', 'third']);
  });

  test('activity retries only after failed presentation and isolates recipients and event kinds', () async {
    final dir = await Directory.systemTemp.createTemp('nchat-activity-');
    addTearDown(() => dir.delete(recursive: true));
    final log = <String>[];
    Future<bool> event(String owner, String kind, {bool fail = false}) =>
        NotificationDelivery(dir)
            .activity(owner, {'kind': kind, 'updateId': 'same'}, () async {
              if (fail) throw const FileSystemException();
              log.add('$owner/$kind');
            });
    await expectLater(
      event('a', 'friend', fail: true),
      throwsA(isA<FileSystemException>()),
    );
    await Future.wait([event('a', 'friend'), event('a', 'friend')]);
    await event('b', 'friend');
    await event('a', 'quest');
    expect(log, ['a/friend', 'b/friend', 'a/quest']);
  });

  test('FCM duplicates, out-of-order clears and stale messages do not overwrite newer notifications', () async {
    final dir = await Directory.systemTemp.createTemp('nchat-delivery-');
    addTearDown(() => dir.delete(recursive: true));
    final log = <String>[];
    Future<bool> event(String owner, String id, int at, {bool clear = false}) =>
        NotificationDelivery(dir).receive(owner, 'room', id, at, () async {
          log.add(id);
        }, clear: clear);
    await Future.wait([event('a', 'first', 40), event('a', 'first', 40)]);
    await event('a', 'second', 41);
    await event('a', 'old read', 40, clear: true);
    await event('a', 'read', 42, clear: true);
    await event('a', 'late', 41);
    await event('b', 'first', 40);
    expect(log, ['first', 'second', 'read', 'first']);
  });
}
