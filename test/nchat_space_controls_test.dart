import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/groups/space_editor.dart';
import 'package:kumaanime/features/nchat/groups/space_media.dart';
import 'package:kumaanime/features/nchat/invitations/space_invites.dart';
import 'package:kumaanime/features/nchat/members/add_members.dart';
import 'package:kumaanime/features/nchat/members/space_members.dart';
import 'package:kumaanime/features/nchat/members/space_roles.dart';
import 'package:kumaanime/features/nchat/widgets/space_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCreateCommunityPage.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const room = Conversation(
    id: 'bookclub',
    kind: 'community',
    ownerId: 'host',
    participants: ['host', 'admin', 'mod', 'helper', 'reader'],
    admins: ['admin'],
    moderators: ['mod'],
    visibility: 'invite',
    privateToken: 'old_code',
    memberRoles: {'helper': 'helperRole'},
    customRoles: {
      'helperRole': {
        'permissions': ['invite', 'moderate'],
      },
    },
  );

  test(
    'custom moderation grants cannot act on peers, self, admins or outsiders',
    () {
      expect(canModerateMember(room, 'helper', 'reader'), isTrue);
      for (final target in ['mod', 'helper', 'admin', 'host', 'outsider']) {
        expect(
          canModerateMember(room, 'helper', target),
          isFalse,
          reason: target,
        );
      }
      expect(canModerateMember(room, 'mod', 'helper'), isFalse);
      expect(canModerateMember(room, 'admin', 'helper'), isTrue);
      expect(canModerateMember(room, 'admin', 'host'), isFalse);
      expect(canModerateMember(room, 'host', 'admin'), isTrue);
      expect(canModerateMember(room, 'reader', 'helper'), isFalse);
    },
  );

  test('invite-only codes require an invite grant and follow rotation, public codes never expose the private token', () {
    expect(spaceLink(room, 'reader'), isNull);
    expect(spaceLink(room, 'outsider'), isNull);
    expect(spaceLink(room, 'helper')?.qr, 'kumaanime://join/private/old_code');
    expect(
      spaceLink(room, 'host', rotated: 'next')?.link,
      'https://n.chat/private/next',
    );
    const listed = Conversation(
      id: 'club',
      kind: 'group',
      participants: ['reader'],
      publicSlug: 'reading',
      visibility: 'public',
      privateToken: 'hidden',
    );
    expect(spaceLink(listed, 'reader', rotated: 'changed'), (
      link: 'https://n.chat/reading',
      qr: 'kumaanime://join/reading',
      code: 'reading',
    ));
    expect(spaceLink(listed, 'other'), isNull);
    const longSlug = Conversation(
      id: 'club',
      participants: ['reader'],
      visibility: 'public',
      publicSlug: 'abcdefghijklmnopqrstuvwx01234567',
    );
    expect(
      spaceLink(longSlug, 'reader')?.code,
      'n.chat/abcdefghijklmnopqrstuvwx01234567',
    );
    expect(spaceLink(room, 'helper')?.code, 'private/old_code');
  });

  test(
    'posting grants, base-role filters and restrictions remain independent',
    () {
      final until = DateTime.utc(2026, 6, 1);
      final before = until.subtract(const Duration(milliseconds: 1));
      final club = Conversation.fromMap({
        ...room.toMap(),
        'postingPolicy': 'moderators',
        'restrictedUntil': {'helper': until.millisecondsSinceEpoch},
        'slowModeSeconds': 60,
        'disappearSeconds': 86400,
      }, room.id);
      expect(club.canPost('reader', at: until), isFalse);
      expect(club.canPost('helper', at: before), isFalse);
      expect(club.canPost('helper', at: until), isTrue);
      expect(club.canPost('outsider', at: until), isFalse);
      expect(
        matchesSpaceMember(club, 'helper', 'restricted', at: before),
        isTrue,
      );
      expect(
        matchesSpaceMember(club, 'helper', 'restricted', at: until),
        isFalse,
      );
      expect(matchesSpaceMember(club, 'helper', 'moderator'), isFalse);
      expect(matchesSpaceMember(club, 'mod', 'moderator'), isTrue);
      expect(matchesSpaceMember(club, 'host', 'admin'), isFalse);
      expect(sameSpaceDetails(room, club, 'reader'), isFalse);
      final cached = Conversation.fromMap(club.toMap(), club.id);
      expect(cached.canPost('helper', at: before), isFalse);
      expect(cached.canPost('helper', at: until), isTrue);
      expect(cached.slowModeSeconds, 60);
      expect(cached.disappearSeconds, 86400);
    },
  );

  test('channel posting permission cannot expand the publisher list', () {
    final channel = Conversation.fromMap({
      ...room.toMap(),
      'kind': 'channel',
    }, room.id);
    expect(channel.canPost('reader'), isFalse);
    expect(channel.canPost('mod'), isTrue);
    final limited = Conversation.fromMap({
      ...channel.toMap(),
      'postingPolicy': 'admins',
    }, room.id);
    expect(limited.canPost('mod'), isFalse);
    expect(limited.canPost('admin'), isTrue);
  });

  test('only ordinary, rule-free groups allow adding friends directly', () {
    final group = Conversation.fromMap({
      ...room.toMap(),
      'kind': 'group',
    }, room.id);
    expect(canAddFriend(group, 'host'), isTrue);
    expect(canAddFriend(group, 'helper'), isFalse);
    expect(canAddFriend(room, 'host'), isFalse);
    for (final patch in [
      {'verification': true},
      {'rules': 'Read me'},
      {'clanId': 'clan'},
      {
        'mutedMembers': ['admin'],
      },
    ]) {
      final locked = Conversation.fromMap({
        ...group.toMap(),
        ...patch,
      }, room.id);
      expect(canAddFriend(locked, 'admin'), isFalse);
    }
  });

  test('an expired inbox preview cannot expose a caption or a stale mention after offline restore', () {
    final stored = <String, dynamic>{
      'participants': ['a', 'b'],
      'lastMessage': 'private caption',
      'lastMessageType': 'image',
      'lastMentions': ['a'],
      'lastMessageExpiresAt': DateTime.utc(2001).toIso8601String(),
    };
    final expired = Conversation.fromMap(stored, 'a_b');
    expect(expired.lastMessage, isEmpty);
    expect(expired.lastMessageType, isEmpty);
    expect(expired.lastMentions, isEmpty);
    expect(expired.toMap()['lastMessage'], isEmpty);
    stored.remove('lastMessageExpiresAt');
    final legacy = Conversation.fromMap(stored, 'a_b');
    expect(legacy.lastMessage, 'private caption');
    expect(legacy.lastMentions, ['a']);
  });

  test(
    'cached expired attachments stay hidden across accounts and media views',
    () {
      final file = ChatMessage.fromMap({
        'senderId': 'guest',
        'type': 'image',
        'mediaUrl': 'https://example.org/image.webp',
        'expiresAt': DateTime.utc(2001).millisecondsSinceEpoch,
      }, 'old');
      final restored = ChatMessage.fromMap(file.toMap(), file.id);
      expect(restored.isHiddenFor('host'), isTrue);
      expect(restored.isHiddenFor('guest'), isTrue);
      expect(
        sharedAttachments([restored], SpaceMediaTab.visuals, 'guest', null),
        isEmpty,
      );
      const legacy = ChatMessage(id: 'forever', senderId: 'host');
      expect(legacy.isHiddenFor('guest'), isFalse);
    },
  );

  test('interests keep first occurrence and ignore case, whitespace and empty tags', () {
    expect(
      spaceInterests('Slice of Life, action, , Action, SLICE OF LIFE,Drama,'),
      ['Slice of Life', 'action', 'Drama'],
    );
  });

  test('typing and receipts do not redraw room details but membership, access and history cutoffs do', () {
    const first = Conversation(id: 'club', participants: ['a']);
    expect(
      sameSpaceDetails(
        first,
        Conversation(
          id: 'club',
          participants: ['a'],
          lastMessage: 'hi',
          typing: {'a': DateTime(2026)},
          lastRead: {'a': DateTime(2026)},
        ),
        'a',
      ),
      isTrue,
    );
    expect(
      sameSpaceDetails(
        first,
        const Conversation(id: 'club', participants: ['a', 'b']),
        'a',
      ),
      isFalse,
    );
    expect(
      sameSpaceDetails(
        first,
        const Conversation(
          id: 'club',
          participants: ['a'],
          mutedMembers: ['a'],
        ),
        'a',
      ),
      isFalse,
    );
    expect(
      sameSpaceDetails(
        first,
        Conversation(
          id: 'club',
          participants: ['a'],
          clearedAt: {'a': DateTime(2026)},
        ),
        'a',
      ),
      isFalse,
    );
  });

  test('attachment browser honors hide, deletion, clearing, type, and secure media URLs', () {
    final cutoff = DateTime.utc(2026, 1, 1);
    ChatMessage file(
      String id, {
      DateTime? date,
      bool deleted = false,
      List<String> hidden = const [],
      String? url,
    }) => ChatMessage(
      id: id,
      senderId: 'sender',
      type: MessageType.file,
      mediaUrl: url ?? 'https://cdn.example.org/$id',
      createdAt: date ?? cutoff.add(const Duration(seconds: 1)),
      deleted: deleted,
      hiddenFor: hidden,
    );
    final messages = [
      file('before', date: cutoff.subtract(const Duration(seconds: 1))),
      file('at', date: cutoff),
      file('removed', deleted: true),
      file('mine', hidden: ['me']),
      file('theirs', hidden: ['other']),
      file('unsupported', url: 'file:///tmp/document'),
      file('credential', url: 'https://user@cdn.example.org/test'),
      file('unsafe', url: 'http://cdn.example.org/test'),
    ];
    expect(
      sharedAttachments(
        messages,
        SpaceMediaTab.files,
        'me',
        cutoff,
      ).map((item) => item.message.id),
      ['theirs'],
    );
    expect(
      sharedAttachments(messages, SpaceMediaTab.voice, 'me', cutoff),
      isEmpty,
    );
  });

  test('links include captions and invitations without duplicated URLs or Markdown delimiters', () {
    const message = ChatMessage(
      id: 'm',
      senderId: 'a',
      type: MessageType.image,
      text: '[show](https://example.org/One_(TV)). https://example.org/One_(TV) n.chat/reading, https://user@wrong.example.org/',
    );
    final links = sharedAttachments([message], SpaceMediaTab.links, 'me', null);
    expect(links.map((item) => item.uri.toString()), [
      'https://example.org/One_(TV)',
      'https://n.chat/reading',
    ]);
  });

  testWidgets(
    'switching from invalid public slug to invite only keeps the draft and unlocks save',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 720);
      final oldSettings = currentUserSettings;
      final oldTheme = appTheme;
      currentUserSettings = SettingsModal(darkMode: false);
      appTheme = AppColors.light;
      addTearDown(() {
        currentUserSettings = oldSettings;
        appTheme = oldTheme;
        tester.view.reset();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.build(appTheme),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: const TextScaler.linear(1.5),
            ),
            child: child!,
          ),
          home: const AndroidCreateCommunityPage(
            initialKind: CommunityKind.community,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField).first;
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Manga club');
      tester.testTextInput.hide();
      await tester.pumpAndSettle();
      Future<void> pick(String label) async {
        await tester.scrollUntilVisible(
          find.text(label),
          170,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.ensureVisible(find.text(label));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      await pick('Public');
      AppIconButton save() => tester.widget<AppIconButton>(
        find.byWidgetPredicate(
          (widget) => widget is AppIconButton && widget.tooltip == 'Save',
        ),
      );
      expect(save().onPressed, isNull);
      await pick('Invite only');
      expect(save().onPressed, isNotNull);
      await tester.scrollUntilVisible(
        find.text('Manga club'),
        -170,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Manga club'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
