import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/chatDiscussion.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';

void main() {
  final sent = DateTime.utc(2026, 1, 2);
  ChatMessage message(int id, {String text = '', bool hidden = false}) =>
      ChatMessage(
        id: 'm$id',
        senderId: 'peer',
        createdAt: sent,
        text: text,
        hiddenFor: hidden ? const ['reader'] : const [],
      );

  test(
    'restored pages respect live edits, tombstones and equal-time cursors',
    () async {
      final stream = StreamController<ChatPage>(sync: true);
      final next = Completer<List<ChatMessage>>();
      final timeline = ChatTimeline(
        owner: 'reader',
        watch: (_, _) => stream.stream,
        older: (cursor) {
          expect(cursor, (time: sent, id: 'm7'));
          return next.future;
        },
      );
      addTearDown(() async {
        timeline.dispose();
        await stream.close();
      });
      timeline.start(
        cached: Future.value([message(9, text: 'old'), message(8), message(7)]),
      );
      stream.add(
        ChatPage([
          message(9, text: 'current'),
          message(8, hidden: true),
        ], fromCache: true),
      );
      await pumpEventQueue();
      expect(timeline.find('m9')?.text, 'current');
      expect(timeline.messages.map((row) => row.id), ['m9', 'm7']);
      timeline.loadMore();
      next.complete([message(6), message(5, hidden: true)]);
      await pumpEventQueue();
      expect(timeline.messages.map((row) => row.id), ['m9', 'm7', 'm6']);
      stream.add(ChatPage([message(9, text: 'server')], fromCache: false));
      expect(timeline.messages.map((row) => row.id), ['m9']);
      expect(timeline.find('m9')?.text, 'server');
    },
  );

  test('pinning equal timestamps preserves page boundaries, edits, hides and deletes', () async {
    final windows = <(ChatCursor?, ChatCursor?, StreamController<ChatPage>)>[];
    final timeline = ChatTimeline(
      owner: 'reader',
      watch: (after, through) {
        final controller = StreamController<ChatPage>(sync: true);
        windows.add((after, through, controller));
        return controller.stream;
      },
    );
    addTearDown(timeline.dispose);
    final cache = Completer<List<ChatMessage>>();
    timeline.start(cached: cache.future);
    final first = [for (var i = 60; i > 30; i--) message(i, hidden: i == 47)];
    windows.first.$3.add(ChatPage(first, fromCache: true));
    timeline.loadMore();
    expect(
      windows,
      hasLength(1),
      reason: 'partial caches cannot determine pagination',
    );
    windows.first.$3.add(ChatPage(first, fromCache: false));
    cache.complete([message(12)]);
    await pumpEventQueue();
    expect(timeline.indexOf('m12'), isNull);
    expect(timeline.indexOf('m47'), isNull);
    expect(timeline.hidden('m47'), isTrue);
    expect(timeline.hidden('m12'), isFalse);
    expect(windows[1].$2, (time: sent, id: 'm31'));
    expect(windows.first.$3.hasListener, isFalse);
    timeline.loadMore();
    timeline.loadMore();
    expect(windows, hasLength(3));
    expect(windows.last.$1, windows[1].$2);
    windows.last.$3.add(ChatPage([message(30), message(29)], fromCache: false));
    expect(timeline.hasMore, isFalse);
    windows[1].$3.add(ChatPage([message(61), ...first], fromCache: false));
    expect(timeline.messages.last.id, 'm29');
    expect(timeline.indexOf('m30'), timeline.indexOf('m31')! + 1);
    windows.last.$3.add(
      ChatPage([message(29, text: 'edited')], fromCache: false),
    );
    expect(timeline.find('m29')?.text, 'edited');
    expect(timeline.find('m30'), isNull);
    expect(timeline.messages.first.id, 'm61');
    expect(timeline.messages.map((m) => m.id).toSet(), hasLength(31));
  });

  test(
    'cache is scoped by clear cutoff, reconnect replaces stale data and errors',
    () async {
      final streams = <StreamController<ChatPage>>[];
      final timeline = ChatTimeline(
        owner: 'reader',
        clearedAt: sent,
        watch: (_, _) {
          final controller = StreamController<ChatPage>(sync: true);
          streams.add(controller);
          return controller.stream;
        },
      );
      final after = ChatMessage(
        id: 'new',
        senderId: 'peer',
        createdAt: sent.add(const Duration(microseconds: 1)),
      );
      timeline.start(cached: Future.value([message(50), after]));
      await pumpEventQueue();
      expect(timeline.messages.single.id, 'new');
      expect(timeline.hidden('m50'), isTrue);
      streams.first.add(const ChatPage([], fromCache: true));
      expect(timeline.messages.single.id, 'new');
      streams.first.addError(StateError('lost connection'));
      expect(timeline.failure, isA<StateError>());
      timeline.start();
      expect(streams.first.hasListener, isFalse);
      streams.last.add(const ChatPage([], fromCache: false));
      expect(timeline.failure, isNull);
      expect(timeline.messages, isEmpty);
      expect(timeline.fromCache, isFalse);
      timeline.dispose();
      expect(streams.last.hasListener, isFalse);
    },
  );

  test('only settled, exhausted history can establish an empty room, even across retries', () async {
    final pages = <StreamController<ChatPage>>[];
    final timeline = ChatTimeline(owner: 'reader', watch: (_, _) {
      final stream = StreamController<ChatPage>(sync: true);
      pages.add(stream);
      return stream.stream;
    })..start();
    addTearDown(() async {
      timeline.dispose();
      for (final stream in pages) { await stream.close(); }
    });
    pages.last.add(const ChatPage([], fromCache: true));
    expect(timeline.confirmedEmpty, isFalse);
    pages.last.add(const ChatPage([], fromCache: false, pending: true));
    expect(timeline.confirmedEmpty, isFalse);
    pages.last.add(ChatPage(List.generate(ChatTimeline.pageSize, (i) => message(i, hidden: true)), fromCache: false));
    expect(timeline.confirmedEmpty, isFalse);
    timeline.loadMore();
    pages.last.add(ChatPage([message(-1)], fromCache: false));
    expect(timeline.confirmedEmpty, isFalse);
    pages.last.add(const ChatPage([], fromCache: false));
    expect(timeline.confirmedEmpty, isTrue);
    pages.last.addError(TimeoutException('offline'));
    timeline.start();
    expect(timeline.confirmedEmpty, isTrue);
    pages.last.add(ChatPage([message(3)], fromCache: false));
    expect(timeline.confirmedEmpty, isFalse);
    pages.last.add(const ChatPage([], fromCache: true));
    expect(timeline.messages.single.id, 'm3');
    expect(timeline.confirmedEmpty, isFalse);
  });

  test('a cleared group cover stays cleared after a legacy inbox restore', () {
    const legacy = {
      'kind': 'group',
      'avatarUrl': 'https://example.org/old-avatar.jpg',
      'bannerUrl': 'https://example.org/old-banner.jpg',
    };
    Conversation restored(Map<String, dynamic> patch) {
      final room = Conversation.fromMap({...legacy, ...patch}, 'group');
      return Conversation.fromMap(room.toMap(), room.id);
    }

    final original = restored({});
    expect(original.avatar, legacy['avatarUrl']);
    expect(original.banner, legacy['bannerUrl']);
    const icon = 'https://ucarecdn.com/074d3f42-191a-4936-96bf-238636cf1b32/';
    final replaced = restored({'avatar': icon, 'banner': ''});
    expect(replaced.avatar, icon);
    expect(replaced.banner, isEmpty);
    expect(restored({'avatar': ''}).avatar, isEmpty);
  });

  test('group receipts require every recipient, survive cache, and ignore former members', () {
    const participants = ['me', 'a', 'b'];
    Conversation room(
      Map<String, DateTime> delivered,
      Map<String, DateTime> read,
    ) => Conversation(
      id: 'group',
      participants: participants,
      lastDelivered: delivered,
      lastRead: read,
      lastMessageId: 'last',
      lastMessageAt: sent,
      clearedAt: {'me': sent},
    );
    final incomplete = room({'a': sent}, {'old': sent, 'me': sent});
    expect(nchatReceipt(incomplete, 'me', null), NChatDelivery.sending);
    expect(nchatReceipt(incomplete, 'me', sent), NChatDelivery.sent);
    final delivered = room({'b': sent}, {'a': sent});
    final cached = Conversation.fromMap(delivered.toMap(), 'group');
    expect(cached.lastMessageId, 'last');
    expect(cached.clearedFor('me'), isTrue);
    expect(cached.clearedFor('b'), isFalse);
    expect(nchatReceipt(cached, 'me', sent), NChatDelivery.delivered);
    expect(
      nchatReceipt(room({}, {'a': sent, 'b': sent}), 'me', sent),
      NChatDelivery.read,
    );
    expect(
      nchatReceipt(delivered, 'me', sent.add(const Duration(microseconds: 1))),
      NChatDelivery.sent,
    );
  });

  test('presence expires and respects visibility, typing excludes self and nonmembers', () {
    final now = DateTime.now();
    final presence = {'online': true, 'lastSeen': now};
    expect(nchatOnline(presence), isTrue);
    expect(
      nchatOnline({
        ...presence,
        'nchatPrefs': {'showOnline': false},
      }),
      isFalse,
    );
    expect(
      nchatOnline({
        ...presence,
        'lastSeen': now.subtract(nchatPresenceLifetime),
      }),
      isFalse,
    );
    expect(
      nchatOnline({
        ...presence,
        'nchatPrefs': {'presence': 'offline'},
      }),
      isFalse,
    );
    final room = Conversation(
      id: 'r',
      participants: const ['me', 'peer'],
      typing: {
        'me': now,
        'peer': now.subtract(const Duration(seconds: 7)),
        'former': now,
      },
    );
    expect(room.hasTypingPeer('me'), isFalse);
    expect(room.hasTypingPeer('peer'), isTrue);
  });

  test(
    'catalog IDs separate media types and providers, not translated labels',
    () {
      NChatShareData title(NChatShareKind kind, String source, String label) =>
          NChatShareData(kind: kind, refId: '42', source: source, title: label);
      final anime = discussionId(title(NChatShareKind.anime, 'AniList', 'A'));
      expect(anime, discussionId(title(NChatShareKind.anime, 'anilist', 'B')));
      expect(
        anime,
        isNot(discussionId(title(NChatShareKind.anime, 'mal', 'A'))),
      );
      expect(
        anime,
        isNot(discussionId(title(NChatShareKind.film, 'anilist', 'A'))),
      );
      expect(
        () => discussionId(title(NChatShareKind.article, 'news', 'A')),
        throwsArgumentError,
      );
    },
  );
}
