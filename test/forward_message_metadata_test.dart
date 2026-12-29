import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

void main() {
  group('ForwardedMessageMetadata', () {
    test('keeps legacy forwarded messages readable', () {
      final legacy = ChatMessage.fromMap({
        'senderId': 'forwarder',
        'type': 'image',
        'forwardedFrom': 'original-user',
      }, 'legacy-message');

      expect(legacy.isForwarded, isTrue);
      expect(legacy.forwardedSenderId, 'original-user');
      expect(legacy.forwardedSenderName, isEmpty);
      expect(legacy.forwardedMessageType, MessageType.image);
    });

    test('captures sender display name and original message type', () {
      const source = ChatMessage(
        id: 'source-message',
        senderId: 'source-user',
        type: MessageType.sticker,
      );

      final metadata = ForwardedMessageMetadata.fromMessage(
        source,
        resolvedSenderName: 'Kuma',
      ).toMap();

      expect(metadata, {
        'forwardedFrom': 'source-user',
        'forwardedFromName': 'Kuma',
        'forwardedMessageType': 'sticker',
      });
    });

    test('preserves the first visible provenance through another forward', () {
      const source = ChatMessage(
        id: 'already-forwarded',
        senderId: 'latest-forwarder',
        type: MessageType.text,
        extras: {
          'forwardedFrom': 'original-user',
          'forwardedFromName': 'Original Name',
          'forwardedMessageType': 'video',
        },
      );

      final metadata = ForwardedMessageMetadata.fromMessage(
        source,
        resolvedSenderName: 'Latest Forwarder',
      ).toMap();

      expect(metadata['forwardedFrom'], 'original-user');
      expect(metadata['forwardedFromName'], 'Original Name');
      expect(metadata['forwardedMessageType'], 'video');
    });

    test('a hidden source cannot be unhidden by forwarding it again', () {
      const source = ChatMessage(
        id: 'hidden-forward',
        senderId: 'latest-forwarder',
        type: MessageType.text,
        extras: {
          'hideSender': true,
          // Simulates legacy leaked fields; accessors and serialization must
          // still suppress them.
          'forwardedFrom': 'original-user',
          'forwardedFromName': 'Original Name',
        },
      );

      expect(source.forwardedSenderId, isEmpty);
      expect(source.forwardedSenderName, isEmpty);
      expect(
        ForwardedMessageMetadata.fromMessage(
          source,
          resolvedSenderName: 'Latest Forwarder',
          hideSender: false,
        ).toMap(),
        const {'hideSender': true},
      );
    });

    test('explicit hide sender serializes no original identity', () {
      const source = ChatMessage(
        id: 'source-message',
        senderId: 'source-user',
        type: MessageType.file,
      );

      final metadata = ForwardedMessageMetadata.fromMessage(
        source,
        resolvedSenderName: 'Kuma',
        hideSender: true,
      ).toMap();

      expect(metadata, const {'hideSender': true});
      expect(metadata, isNot(contains('forwardedFrom')));
      expect(metadata, isNot(contains('forwardedFromName')));
    });
  });
}
