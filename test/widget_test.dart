import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/models/subtitle.dart';

void main() {
  group('UserProfile', () {
    test('round-trips all fields through toMap/fromMap', () {
      final profile = UserProfile(
        displayName: 'Kuma',
        nickname: 'Kuma',
        avatarUrl: '😺',
        bannerUrl: 'data:image/jpeg;base64,abc',
        username: 'kuma_chan',
        bio: 'I like anime',
        customStatus: 'watching',
        pronouns: 'they/them',
        countryCode: 'ID',
        badge: 'Otaku',
        edition: 'Beta',
        avatarDecorationId: 'ring',
        usernameEffectId: 'sakura',
      )
        ..fontStyle = 'serif'
        ..displayNameStyle = 'gradient'
        ..accentColor = 0xFF00FF00;
      final restored = UserProfile.fromMap(profile.toMap());
      expect(restored.nickname, 'Kuma');
      expect(restored.displayName, 'Kuma');
      expect(restored.effect, 'sakura');
      expect(restored.decorations, ['ring']);
      expect(restored.accentColor, 0xFF00FF00);
      expect(restored.pronouns, 'they/them');
      expect(restored.bio, 'I like anime');
      expect(restored.customStatus, 'watching');
    });

    test('maps the real Firestore document shape', () {
      final restored = UserProfile.fromMap({
        'anonymous': false,
        'avatar': 'https://iili.io/a.jpg',
        'avatarDecorationId': 'none',
        'avatarFrameId': 'default',
        'avatarUrl': 'https://iili.io/a.jpg',
        'badge': 'Founder',
        'badges': ['MEMBER'],
        'bannerUrl': 'https://iili.io/b.png',
        'bio': '',
        'countryCode': '',
        'customStatus': '',
        'displayName': 'rayhan',
        'edition': 'Member',
        'nickname': 'rayhan',
        'permissions': ['Contributor', 'Admin', 'Founder'],
        'photoURL': 'https://iili.io/a.jpg',
        'pronouns': '',
        'role': 'founder',
        'status': 'Verified',
        'themeId': 1,
        'username': 'rayh4ze',
        'usernameEffect': {
          'color': 4280526170,
          'effectType': 'Neon',
          'font': 'Gg',
        },
        'usernameEffectId': 'neon',
      });
      expect(restored.avatarUrl, 'https://iili.io/a.jpg');
      expect(restored.badge, 'Founder');
      expect(restored.badges, ['MEMBER']);
      expect(restored.permissions.length, 3);
      expect(restored.role, 'founder');
      expect(restored.status, 'Verified');
      expect(restored.themeId, 1);
      expect(restored.usernameEffect.color, 4280526170);
      expect(restored.usernameEffect.effectType, 'Neon');
      expect(restored.usernameEffect.font, 'Gg');
      expect(restored.anonymous, isFalse);
    });

    test('survives an empty or legacy document without crashing', () {
      final bare = UserProfile.fromMap({});
      expect(bare.avatarUrl, '');
      expect(bare.themeId, 1);
      expect(bare.usernameEffect.color, isNull);

      final legacy = UserProfile.fromMap({
        'nickname': 'Old',
        'avatar': 'x.png',
        'banner': 'y.png',
        'aboutMe': 'legacy bio',
        'decorations': ['ring'],
        'accentColor': 0xFF112233,
      });
      expect(legacy.displayName, 'Old');
      expect(legacy.avatarUrl, 'x.png');
      expect(legacy.bannerUrl, 'y.png');
      expect(legacy.bio, 'legacy bio');
      expect(legacy.decorations, ['ring']);
      expect(legacy.accentColor, 0xFF112233);
    });

    test('copy produces independent instance', () {
      final a = UserProfile(nickname: 'A', avatarDecorationId: 'ring');
      final b = a.copy()..nickname = 'B';
      b.avatarDecorationId = 'glow';
      expect(a.nickname, 'A');
      expect(a.decorations, ['ring']);
    });
  });

  group('ChatMessage', () {
    test('round-trips through toMap/fromMap', () {
      final message = ChatMessage(
        id: 'm1',
        senderId: 'u1',
        type: MessageType.image,
        text: 'caption',
        mediaUrl: 'https://example.com/a.jpg',
        replyToId: 'm0',
        replyPreview: 'hello',
        reactions: const {
          '👍': ['u2']
        },
        edited: true,
        createdAt: DateTime(2026, 9, 7, 12, 30),
      );
      final restored = ChatMessage.fromMap(message.toMap(), 'm1');
      expect(restored.type, MessageType.image);
      expect(restored.reactions['👍'], ['u2']);
      expect(restored.edited, true);
      expect(restored.createdAt, DateTime(2026, 9, 7, 12, 30));
    });

    test('preview labels media types', () {
      expect(
        const ChatMessage(id: '1', senderId: 'u', type: MessageType.gif)
            .preview,
        contains('GIF'),
      );
      expect(
        const ChatMessage(
                id: '2', senderId: 'u', type: MessageType.text, text: 'hi')
            .preview,
        'hi',
      );
    });
  });

  group('Conversation', () {
    test('otherParticipant returns the peer', () {
      const conv = Conversation(id: 'a_b', participants: ['a', 'b']);
      expect(conv.otherParticipant('a'), 'b');
      expect(conv.otherParticipant('b'), 'a');
    });
  });

  group('SubtitleTrack', () {
    test('round-trips with source label', () {
      const track = SubtitleTrack(
        language: 'English',
        url: 'subsource:some/link',
        format: 'zip',
        source: 'SubSource',
      );
      final restored = SubtitleTrack.fromMap(track.toMap());
      expect(restored.source, 'SubSource');
      expect(restored.url, 'subsource:some/link');
    });
  });
}
