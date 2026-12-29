import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/forward/forward_batch.dart';
import 'package:kumaanime/features/nchat/forward/forward_models.dart';

void main() {
  const recipients = [
    NChatForwardTarget(conversationId: 'first', name: 'Dewi'),
    NChatForwardTarget(conversationId: 'second', name: 'Nakamura'),
  ];
  const sources = [
    ChatMessage(
      id: 'photo',
      senderId: 'owner',
      type: MessageType.image,
      text: 'Photo caption',
      replyPreview: 'Sensitive',
      mediaUrl: 'https://example.org/p.jpg',
      extras: {'replySenderName': 'Original', 'width': 600},
    ),
    ChatMessage(id: 'body', senderId: 'owner', text: 'Normal text'),
    ChatMessage(
      id: 'link',
      senderId: 'owner',
      text: 'Optional caption',
      extras: {
        'subtype': 'share',
        'share': {'kind': 'anime', 'title': 'Title', 'refId': '1'},
        'forwardCaption': 'From last relay',
      },
    ),
  ];

  test('retry resumes at the failed message without repeating successful deliveries or notes', () async {
    final calls = <String>[];
    var offline = true;
    final batch = ForwardBatch(
      targets: recipients,
      messages: sources,
      caption: 'Note',
      deliver: (target, message, caption) async {
        calls.add('${target.conversationId}/${message.id}/$caption');
        if (target == recipients.first && message == sources[1] && offline) {
          throw Exception('offline');
        }
      },
    );
    addTearDown(batch.dispose);
    await batch.run();
    expect(batch.sent, 4);
    expect(batch.sentTo('first'), 1);
    expect(batch.failureFor('first'), ForwardFailure.failed);
    expect(batch.sentTo('second'), 3);
    offline = false;
    await batch.run();
    expect(batch.complete, isTrue);
    expect(batch.failureFor('first'), isNull);
    expect(calls, [
      'first/photo/Note',
      'first/body/',
      'second/photo/Note',
      'second/body/',
      'second/link/',
      'first/body/',
      'first/link/',
    ]);
  });

  test(
    'a row retry resumes only that failed recipient, even with other failures',
    () async {
      final attempts = <String>[];
      var offline = true;
      final batch = ForwardBatch(
        targets: [
          ...recipients,
          const NChatForwardTarget(conversationId: 'third', name: 'Tia'),
        ],
        messages: sources.take(2).toList(),
        caption: 'Note',
        deliver: (target, message, caption) async {
          attempts.add('${target.conversationId}/${message.id}/$caption');
          if (offline && target != recipients.first && message == sources[1]) {
            throw Exception('offline');
          }
        },
      );
      addTearDown(batch.dispose);
      await batch.run();
      offline = false;
      await Future.wait([batch.retry('third'), batch.retry('third')]);
      expect(batch.sent, 5);
      expect(batch.failureFor('second'), ForwardFailure.failed);
      expect(batch.failureFor('third'), isNull);
      await batch.retry('first');
      await batch.run();
      expect(attempts, [
        'first/photo/Note',
        'first/body/',
        'second/photo/Note',
        'second/body/',
        'third/photo/Note',
        'third/body/',
        'third/body/',
        'second/body/',
      ]);
    },
  );

  test('a paused batch finishes in-flight work and does not double-submit on concurrent taps', () async {
    final started = Completer<void>();
    final done = Completer<void>();
    final calls = <String>[];
    final batch = ForwardBatch(
      targets: recipients,
      messages: sources,
      caption: '',
      deliver: (target, message, _) async {
        calls.add('${target.conversationId}/${message.id}');
        if (!started.isCompleted) started.complete();
        await done.future;
      },
    );
    addTearDown(batch.dispose);
    final task = batch.run();
    await started.future;
    await batch.run();
    batch.pause();
    done.complete();
    await task;
    expect(calls, ['first/photo']);
    expect(batch.sent, 1);
    await batch.run();
    expect(calls, [
      'first/photo',
      'first/body',
      'first/link',
      'second/photo',
      'second/body',
      'second/link',
    ]);
  });

  test(
    'a blocked chat does not prevent delivery to another recipient',
    () async {
      final batch = ForwardBatch(
        targets: recipients,
        messages: sources,
        caption: '',
        deliver: (target, _, _) async {
          if (target == recipients.first) throw const ChatAccessDenied('first');
        },
      );
      addTearDown(batch.dispose);
      await batch.run();
      expect(batch.failureFor('first'), ForwardFailure.restricted);
      expect(batch.sentTo('second'), 3);
      expect(batch.complete, isFalse);
    },
  );

  test('preview can omit captions but not text, keeps rich data and never exposes old replies or notes', () {
    final photo = forwardPreview(sources.first, hideCaption: true);
    expect(photo.text, isEmpty);
    expect(photo.replyPreview, isEmpty);
    expect(photo.mediaUrl, sources.first.mediaUrl);
    expect(photo.extras, {'width': 600});
    expect(forwardPreview(sources[1], hideCaption: true).text, 'Normal text');
    final link = forwardPreview(sources.last, hideCaption: true);
    expect(link.text, isEmpty);
    expect(link.extras['share'], sources.last.extras['share']);
    expect(link.extras.containsKey('forwardCaption'), isFalse);
    expect(
      forwardPreview(sources.last, hideCaption: false).text,
      'Optional caption',
    );
  });

  test(
    'short-lived media cannot become a forwarded attachment or share poster',
    () {
      const signed = 'https://example.org/image?X-Amz-Expires=60';
      expect(
        canForwardMessage(
          const ChatMessage(id: 'photo', senderId: 'me', mediaUrl: signed),
          'me',
        ),
        isFalse,
      );
      expect(
        canForwardMessage(
          const ChatMessage(
            id: 'share',
            senderId: 'me',
            extras: {
              'share': {'poster': signed},
            },
          ),
          'me',
        ),
        isFalse,
      );
      expect(
        canForwardMessage(
          const ChatMessage(
            id: 'stable',
            senderId: 'me',
            mediaUrl: 'https://example.org/image?width=500',
          ),
          'me',
        ),
        isTrue,
      );
    },
  );

  test('friends without prior conversations are searchable but not recent', () {
    const friend = NChatForwardTarget(
      conversationId: 'new',
      name: 'Rizky',
      friend: true,
      newDirect: true,
      searchAlias: '@riZ',
    );
    expect(friend.matches(ForwardSection.recent, ''), isFalse);
    expect(friend.matches(ForwardSection.recent, '@riz'), isTrue);
    expect(friend.matches(ForwardSection.friends, ''), isTrue);
    expect(friend.matches(ForwardSection.groups, 'rizky'), isFalse);
  });
}
