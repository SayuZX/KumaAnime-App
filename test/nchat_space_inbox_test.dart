import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/controllers/discovery_controller.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/invitations/invite_inbox.dart';
import 'package:kumaanime/features/nchat/repositories/board_reads.dart';
import 'package:kumaanime/features/nchat/repositories/discovery_repository.dart';
import 'package:kumaanime/features/nchat/widgets/inbox_navigation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final now = DateTime.utc(2026, 4, 1);
  Conversation room(
    String id, {
    String kind = 'community',
    String visibility = 'public',
    List<String> topics = const [],
    bool joined = false,
    bool clan = false,
    int count = 20,
    int age = 1,
    DateTime? board,
  }) => Conversation(
    id: id,
    kind: kind,
    visibility: visibility,
    name: id,
    interests: topics,
    participants: [if (joined) 'me'],
    subscriberCount: count,
    clanId: clan ? 'guild' : '',
    lastBoardAt: board,
    lastMessageAt: now.subtract(Duration(days: age)),
  );

  test(
    'legacy clan groups stay out of public discovery and the Groups category',
    () {
      final clan = room('guild', kind: 'group', clan: true);
      final discussion = room('discussion_2', kind: 'group');
      expect(InboxSpace.of(clan), InboxSpace.clans);
      expect(InboxSpace.of(discussion), InboxSpace.groups);
      expect(InboxSpace.of(room('community')), InboxSpace.communities);
      final found = rankPublicSpaces(
        [
          clan,
          discussion,
          room('wrong kind'),
          room('joined', kind: 'group', joined: true),
          room('private', kind: 'group', visibility: 'private'),
          room('invite', kind: 'group', visibility: 'invite'),
          discussion,
        ],
        uid: 'me',
        kind: 'group',
        now: now,
      );
      expect(found.map((c) => c.id), ['discussion_2']);
    },
  );

  test(
    'recommendations require real topic overlap and break ties by activity',
    () {
      final rooms = [
        room('unrelated', topics: ['music'], count: 1000000),
        room('stale', topics: ['sports'], age: 90, count: 9000),
        room('board', topics: ['Sports', 'sports'], board: now),
        room('both', topics: ['sports', 'drama'], age: 4),
      ];
      final topics = DiscoveryRepository.parseInterests(
        ' Sports; DRAMA, Sports, \n',
      );
      final recommended = rankPublicSpaces(
        rooms,
        uid: 'me',
        kind: 'community',
        now: now,
        interests: topics.toSet(),
      );
      expect(recommended.map((c) => c.id), ['both', 'board', 'stale']);
      expect(
        rankPublicSpaces(
          rooms,
          uid: 'me',
          kind: 'community',
          now: now,
        ).first.id,
        'unrelated',
      );
    },
  );

  test(
    'board markers never regress and interests only follow their account',
    () async {
      final box = await Hive.openBox(
        HiveBox.kumaanime.boxName,
        bytes: Uint8List(0),
      );
      addTearDown(box.close);
      await BoardReads.mark('a', 'id', now);
      await BoardReads.mark(
        'a',
        'id',
        now.subtract(const Duration(seconds: 1)),
      );
      expect(BoardReads.unseen('a', 'id', now), isFalse);
      expect(
        BoardReads.unseen('a', 'id', now.add(const Duration(microseconds: 1))),
        isTrue,
      );
      expect(BoardReads.unseen('b', 'id', now), isTrue);
      await DiscoveryRepository('a', 'community').saveInterests(['art']);
      expect(DiscoveryRepository('a', 'group').interests, ['art']);
      expect(DiscoveryRepository('b', 'community').interests, isEmpty);
    },
  );

  test('pasted links and private codes are not sent to public search', () {
    final token = 'a' * 32;
    for (final input in [
      'https://n.chat/romance',
      'private/$token',
      'n.chat/private/$token',
      'kumaanime://join/private/$token',
      'kumaanime://chat?id=private/$token',
      token,
      't_$token',
    ]) {
      expect(isChatInviteQuery(input), isTrue, reason: input);
    }
    expect(isChatInviteQuery('romance'), isFalse);
    expect(isChatInviteQuery('n.chat.example/romance'), isFalse);
  });

  Widget host(Widget child) {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
    return MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            disableAnimations: true,
            textScaler: TextScaler.linear(2),
          ),
          child: SizedBox(width: 320, child: child),
        ),
      ),
    );
  }

  testWidgets(
    'capsules preserve readable activity counts and reveal distant tabs at large scale',
    (tester) async {
      var selected = InboxSpace.chats;
      await tester.pumpWidget(
        host(
          StatefulBuilder(
            builder: (_, update) => InboxNavigation(
              active: selected,
              indicators: const {InboxSpace.groups: (unread: 123, board: true)},
              onSelected: (tab) => update(() => selected = tab),
            ),
          ),
        ),
      );
      await tester.ensureVisible(find.text('Groups'));
      await tester.pumpAndSettle();
      expect(
        find.bySemanticsLabel(RegExp('123 unread messages, Board update')),
        findsOneWidget,
      );
      await tester.ensureVisible(find.text('Clans'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Clans'));
      await tester.pumpAndSettle();
      expect(selected, InboxSpace.clans);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'public join remains disabled until the displayed rules are accepted',
    (tester) async {
      await tester.pumpWidget(
        host(
          const SingleChildScrollView(
            child: InvitationPreview(
              uid: 'me',
              room: Conversation(
                id: 'art',
                participants: ['other'],
                kind: 'community',
                name: 'Art',
                visibility: 'public',
                rules: 'Credit artists.',
                welcome: 'Share your work.',
              ),
            ),
          ),
        ),
      );
      expect(find.text('Credit artists.'), findsOneWidget);
      expect(find.text('Share your work.'), findsOneWidget);
      AppButton join() =>
          tester.widget<AppButton>(find.widgetWithText(AppButton, 'Join'));
      expect(join().onPressed, isNull);
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(join().onPressed, isNotNull);
    },
  );
}
