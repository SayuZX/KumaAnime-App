import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/home/models/folders.dart';
import 'package:kumaanime/features/nchat/home/models/search.dart';
import 'package:kumaanime/features/nchat/home/widgets/swipeable_conversation.dart';

void main() {
  test('2,048 rooms can share message IDs without crossing a per-user clear or hiding a different room', () {
    final index = HomeSearchIndex();
    final at = DateTime.utc(2026, 1, 1);
    for (var i = 0; i < 2048; i++) {
      final room = Conversation(
        id: 'room$i',
        participants: ['me', 'peer$i'],
        clearedAt: i.isEven ? {'me': at} : const {},
      );
      index.addRoom(room, 'me', null, 'workspace $i');
      index.addMessages(room, 'me', [
        ChatMessage(
          id: 'post',
          text: 'agenda $i',
          senderId: 'peer$i',
          createdAt: at,
        ),
      ]);
    }
    expect(index.matches('room2047', 'workspace 2047'), isTrue);
    final hits = index
        .search(HomeSearchTab.messages, 'agenda 204', null)
        .map((hit) => hit.room.id)
        .toSet();
    expect(hits, {'room2041', 'room2043', 'room2045', 'room2047'});
    index.removeRoom('room2043');
    expect(index.matches('room2043', 'workspace'), isFalse);
    expect(
      index
          .search(HomeSearchTab.messages, 'agenda 204', null)
          .map((h) => h.room.id),
      unorderedEquals(['room2041', 'room2045', 'room2047']),
    );
  });
  test(
    'moving visible pins leaves every archived and filtered slot intact',
    () {
      const order = ['hidden', 'a', 'archived', 'b', 'c', 'muted'];
      expect(reorderVisible(order, ['a', 'b', 'c'], 2, 0), [
        'hidden',
        'c',
        'archived',
        'a',
        'b',
        'muted',
      ]);
      expect(reorderVisible(order, ['a', 'b', 'c'], 0, 2), [
        'hidden',
        'b',
        'archived',
        'c',
        'a',
        'muted',
      ]);
    },
  );

  test('folder exclusions win over automatic membership and legacy clan groups are distinct', () {
    final rule = FolderRule(
      const NChatFolder(
        id: 'a',
        name: 'Work',
        conversationIds: ['direct'],
        excludedConversationIds: ['omit'],
      ),
      ['a:group', 'aa:clan'],
    );
    const direct = Conversation(id: 'direct', participants: ['me', 'peer']);
    const group = Conversation(
      id: 'group',
      participants: ['me'],
      kind: 'group',
    );
    const clan = Conversation(
      id: 'clan',
      participants: ['me'],
      kind: 'group',
      clanId: 'team',
    );
    const omit = Conversation(id: 'omit', participants: ['me'], kind: 'group');
    expect(rule.matches(group), isTrue);
    expect(rule.matches(direct), isTrue);
    expect(rule.matches(clan), isFalse);
    expect(rule.matches(omit), isFalse);
  });

  test('tiny swipes never commit and long gestures change the action', () {
    expect(swipeSlot(39, 320), isNull);
    expect(swipeSlot(-40, 320), isNull);
    expect(swipeSlot(80, 320), SwipeSlot.start);
    expect(swipeSlot(-90, 320), SwipeSlot.end);
    expect(swipeSlot(190, 320), SwipeSlot.startFull);
    expect(swipeSlot(-200, 320), SwipeSlot.endFull);
    expect(swipeSlot(265, 1024), SwipeSlot.startFull);
  });

  test('removing a message invalidates the cached result including its previous summary', () {
    const original = Conversation(id: 'dm', participants: ['a', 'b']);
    const deleted = Conversation(
      id: 'dm',
      participants: ['a', 'b'],
      lastMessageId: 'latest',
      lastMessageType: 'deleted',
    );
    const row = ChatMessage(id: 'latest', senderId: 'b', text: 'screening');
    final index = HomeSearchIndex()..addMessages(original, 'a', [row]);
    expect(
      index.search(HomeSearchTab.messages, 'screening', null).single.message.id,
      'latest',
    );
    index.addMessages(deleted, 'a', [row]);
    expect(index.search(HomeSearchTab.messages, 'screening', null), isEmpty);
  });

  test('cache search does not resurrect hidden, cleared, expired or removed messages', () {
    final index = HomeSearchIndex();
    final at = DateTime(2025, 2, 3, 23, 59);
    final room = Conversation(
      id: 'a',
      participants: const ['me'],
      clearedAt: {'me': at},
    );
    final now = at.add(const Duration(minutes: 1));
    index.addMessages(room, 'me', [
      ChatMessage(id: 'cleared', senderId: 'you', text: 'note', createdAt: at),
      ChatMessage(
        id: 'deleted',
        senderId: 'you',
        text: 'note',
        createdAt: now,
        deleted: true,
      ),
      ChatMessage(
        id: 'hidden',
        senderId: 'you',
        text: 'note',
        createdAt: now,
        hiddenFor: const ['me'],
      ),
      ChatMessage(
        id: 'expired',
        senderId: 'you',
        text: 'note',
        createdAt: now,
        expiresAt: DateTime.utc(2000),
      ),
      ChatMessage(
        id: 'kept',
        senderId: 'you',
        text: 'Note https://example.test',
        createdAt: now,
      ),
      ChatMessage(
        id: 'file',
        senderId: 'you',
        type: MessageType.file,
        createdAt: now,
        extras: const {'fileName': 'Notes.pdf'},
      ),
    ]);
    expect(
      index
          .search(HomeSearchTab.messages, 'note', now)
          .map((h) => h.message.id),
      ['kept', 'file'],
    );
    expect(
      index.search(HomeSearchTab.files, 'pdf', now).single.message.id,
      'file',
    );
    expect(
      index.search(HomeSearchTab.links, 'note', now).single.message.id,
      'kept',
    );
    expect(index.search(HomeSearchTab.messages, 'note', at), isEmpty);
  });

  test('local search handles nicknames, exact UIDs, literal punctuation and astral codepoints', () {
    final index = HomeSearchIndex();
    const room = Conversation(id: 'dm', participants: ['me', 'OtherUid']);
    index.addRoom(room, 'me', const {
      'username': 'sky.blue',
    }, 'Personal nickname');
    expect(index.matches('dm', 'otheruid'), isTrue);
    expect(index.matches('dm', 'personal'), isTrue);
    expect(index.matches('dm', 'sky.blue'), isTrue);
    final value = '${'a' * 20}\u{1D11E}${'b' * 19}[test]';
    final excerpt = searchSnippet(value, '[test]');
    expect(excerpt.startsWith('…\u{1D11E}'), isTrue);
    expect(excerpt.endsWith('[test]'), isTrue);
  });
}
