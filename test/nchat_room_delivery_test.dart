import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/chat_room/controllers/reactions.dart';
import 'package:kumaanime/features/nchat/chat_room/services/room_delivery.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';

void main() {
  test('late cache is discarded after a concurrent live page and reconnect rebuilds a large unique timeline', () async {
    final stream = StreamController<ChatPage>.broadcast(sync: true);
    final cache = Completer<List<ChatMessage>>();
    final rows = List.generate(
      4096,
      (index) => ChatMessage(
        id: '$index',
        senderId: 'peer',
        text: 'entry $index',
        createdAt: DateTime.utc(2026).subtract(Duration(seconds: index)),
      ),
    );
    final timeline = ChatTimeline(owner: 'me', watch: (_, _) => stream.stream);
    addTearDown(() async {
      timeline.dispose();
      await stream.close();
    });
    timeline.start(cached: cache.future);
    stream.add(
      ChatPage([rows.first, rows.first, ...rows.skip(1)], fromCache: false),
    );
    cache.complete([rows.last]);
    await cache.future;
    expect(timeline.indexOf('4095'), 4095);
    expect(timeline.find('0')?.text, 'entry 0');
    stream.addError(const NovaMemberException('unavailable', 'offline'));
    expect(timeline.failure, isA<NovaMemberException>());
    timeline.start(cached: Future.value(rows));
    stream.add(
      ChatPage([
        const ChatMessage(id: 'new', senderId: 'me', text: 'delivered'),
        ...rows,
      ], fromCache: false),
    );
    await Future<void>.delayed(Duration.zero);
    expect(timeline.failure, isNull);
    expect(timeline.indexOf('4095'), 4096);
    expect(timeline.messages.first.text, 'delivered');
  });
  test(
    'restart preserves retry ID, upload checkpoint, and original ordering',
    () {
      final pending = PendingText(
        sender: 'me',
        text: 'Weekend',
        type: MessageType.image,
        original: true,
        localPath: '/private/room/example.jpg',
        extras: const {'albumId': 'a'},
        reply: const ChatMessage(
          id: 'quote',
          senderId: 'other',
          text: 'Photos?',
        ),
        replyName: 'Other',
      )..uploaded = 'https://example.org/example.jpg';
      final saved = pending.toMap('room');
      final restored = PendingText.fromMap(saved);
      final queue = RoomOutbox();
      addTearDown(queue.dispose);
      queue.stage(restored);
      queue.stage(PendingText.fromMap(saved));
      expect(queue.snapshot.single.message.id, pending.message.id);
      expect(restored.reply?.id, 'quote');
      expect(restored.message.extras['albumId'], 'a');
      expect(restored.uploaded, pending.uploaded);
      expect(restored.localPath, pending.localPath);
      expect(restored.original, isTrue);
      queue.acknowledge([
        ChatMessage(
          id: 'foreign',
          senderId: 'other',
          extras: {'clientMessageId': pending.message.id},
        ),
      ]);
      expect(queue.contains(restored), isTrue);
      queue.acknowledge([
        ChatMessage(
          id: 'remote',
          senderId: 'me',
          extras: {'clientMessageId': pending.message.id},
        ),
      ]);
      expect(queue.snapshot, isEmpty);
    },
  );

  test('manual pause survives restart with filename, HD quality and retry identity', () {
    final image = PendingText(
      sender: 'me',
      text: 'Caption',
      type: MessageType.image,
      reply: null,
      replyName: '',
      localPath: '/spool/source.jpg',
      extras: const {
        'fileName': 'Evening.jpg', 'mediaQuality': 'hd',
        'width': 760, 'height': 1240, 'albumId': 'outgoing',
      },
    )..paused = true;
    final restarted = PendingText.fromMap(image.toMap('home'));
    expect(restarted.paused, isTrue);
    expect(restarted.message.id, image.message.id);
    expect(restarted.message.extras['fileName'], 'Evening.jpg');
    expect(restarted.message.extras['mediaQuality'], 'hd');
    expect(restarted.message.extras['width'], 760);
    expect(restarted.message.extras['height'], 1240);
    expect(restarted.message.extras['albumId'], 'outgoing');
    final old = image.toMap('home')..remove('paused');
    expect(PendingText.fromMap(old).paused, isFalse);
  });

  test('an expiring reply does not persist the original message body', () {
    final reply = ChatMessage(
      id: 'private',
      senderId: 'peer',
      text: 'private body',
      expiresAt: DateTime.utc(2060),
    );
    final item = PendingText(
      sender: 'me',
      text: 'Response',
      reply: reply,
      replyName: 'Peer',
    );
    final after = PendingText.fromMap(item.toMap('room'));
    expect(after.reply?.text, isEmpty);
    expect(after.message.replyPreview, isEmpty);
    expect(after.reply?.expiresAt, reply.expiresAt);
    expect(after.reply?.id, 'private');
  });

  test('an echo with a client id wins even if the server response has already arrived', () {
    final queue = RoomOutbox();
    addTearDown(queue.dispose);
    final pending = PendingText(
      sender: 'me',
      text: 'hello',
      reply: null,
      replyName: '',
    )..serverId = 'server';
    queue.stage(pending);
    queue.acknowledge([
      ChatMessage(
        id: 'copy',
        senderId: 'peer',
        extras: {'clientMessageId': pending.message.id},
      ),
    ]);
    expect(queue.contains(pending), isTrue);
    queue.acknowledge([ChatMessage(id: 'server', senderId: 'me')]);
    expect(queue.snapshot, isEmpty);
  });

  test('a transient disconnect retries but a posting restriction needs intervention', () {
    expect(
      RoomDelivery.transient(
        const NovaMemberException('unavailable', 'offline'),
      ),
      isTrue,
    );
    expect(RoomDelivery.transient(TimeoutException('ack')), isTrue);
    expect(
      RoomDelivery.transient(
        const NovaMemberException('permission-denied', 'blocked'),
      ),
      isFalse,
    );
    expect(
      RoomDelivery.transient(
        const NovaMemberException('failed-precondition', 'slow_mode'),
      ),
      isFalse,
    );
  });

  test('rapid replacement rolls back only the failed operation without erasing a peer', () async {
    final sent = <String>[];
    final replies = <Completer<bool>>[];
    final controller = ReactionController('me', (emoji) {
      sent.add(emoji);
      final next = Completer<bool>();
      replies.add(next);
      return next.future;
    });
    addTearDown(controller.dispose);
    controller.sync(const {});
    final result = controller.toggle('one');
    await controller.toggle('two');
    const snapshot = {
      'one': ['me', 'friend'],
    };
    controller.sync(snapshot);
    expect(controller.visible(snapshot), {
      'one': ['friend'],
      'two': ['me'],
    });
    expect(sent, ['one']);
    replies.first.complete(true);
    await pumpEventQueue();
    expect(sent, ['one', 'two']);
    replies.last.complete(false);
    await result;
    expect(controller.visible(snapshot), snapshot);
  });

  test(
    'removing a reaction before the first ACK sends two serialized toggles',
    () async {
      final sent = <String>[];
      final first = Completer<bool>();
      final controller = ReactionController('me', (emoji) {
        sent.add(emoji);
        return sent.length == 1 ? first.future : Future.value(true);
      });
      addTearDown(controller.dispose);
      final result = controller.toggle('heart');
      await controller.toggle('heart');
      first.complete(true);
      await result;
      expect(sent, ['heart', 'heart']);
      expect(controller.visible(const {}), isEmpty);
    },
  );

  test('history windows reuse unchanged message instances and recover from stream errors', () async {
    final pages = StreamController<ChatPage>(sync: true);
    final timeline = ChatTimeline(owner: 'me', watch: (_, _) => pages.stream)
      ..start();
    addTearDown(() async {
      timeline.dispose();
      await pages.close();
    });
    ChatPage page(String text) => ChatPage([
      ChatMessage(id: 'new', senderId: 'peer', text: text),
      ChatMessage(
        id: 'older',
        senderId: 'peer',
        reactions: {
          'a': ['me'],
        },
      ),
    ], fromCache: false);
    pages.add(page('before'));
    final older = timeline.find('older');
    pages.addError(TimeoutException('temporary'));
    pages.add(page('after'));
    expect(timeline.failure, isNull);
    expect(timeline.find('new')?.text, 'after');
    expect(timeline.find('older'), same(older));
  });

  test(
    'album never merges peer copies, messages across unread, or reacted photos',
    () {
      ChatMessage photo(
        String id, {
        String owner = 'me',
        String? source,
        String? caption,
        bool reacted = false,
      }) => ChatMessage(
        id: id,
        senderId: owner,
        createdAt: DateTime.utc(2026),
        type: MessageType.image,
        mediaUrl: 'https://example.org/$id',
        extras: {
          'albumId': 'shared',
          if (source != null) 'forwardedFrom': source,
          if (caption != null) 'forwardCaption': caption,
        },
        reactions: reacted
            ? const {
                'heart': ['peer'],
              }
            : const {},
      );
      final rows = [
        photo('new'),
        photo('middle'),
        photo('old'),
        photo('peer', owner: 'peer'),
        photo('reacted', reacted: true),
      ];
      expect(roomAlbum(rows, 0, 'middle').map((m) => m.id), ['middle', 'new']);
      expect(roomAlbum(rows, 2, 'middle'), isEmpty);
      expect(roomAlbum(rows, 3, ''), isEmpty);
      expect(roomAlbum(rows, 4, ''), isEmpty);
      final group = [
        photo('b', source: 'origin'),
        photo('a', source: 'origin', caption: 'See this'),
        photo('different', source: 'stranger'),
        photo('original'),
      ];
      expect(roomAlbum(group, 0, '').map((m) => m.id), ['a', 'b']);
      expect(roomAlbum(group, 2, ''), isEmpty);
      expect(roomAlbum(group, 3, ''), isEmpty);
      expect(
        roomAlbum(
          [
            photo('copy', source: 'origin', caption: 'New caption'),
            group.first,
          ],
          0,
          '',
        ),
        isEmpty,
      );
    },
  );
}
