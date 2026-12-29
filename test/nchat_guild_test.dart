import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/services/nova_world_cloud.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/nchat.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('a second inbox subscriber receives the latest snapshot; logout clears it and stops the feed', () async {
    final stream = StreamController<List<Conversation>>();
    addTearDown(stream.close);
    final feed = InboxFeed('me', () => stream.stream);
    final seen = <List<Conversation>>[];
    final dock = feed.watch().listen(seen.add);
    const rooms = [
      Conversation(id: 'guild', participants: ['me']),
    ];
    stream.add(rooms);
    await pumpEventQueue();
    expect(await feed.watch().first, rooms);
    await pumpEventQueue();
    expect(seen.single, rooms);
    expect(stream.hasListener, isTrue);
    await dock.cancel();
    expect(stream.hasListener, isFalse);
    expect(await feed.watch().isEmpty, isTrue);
  });

  test('private and legacy links preserve case, ID, QR, and explicit 32-character public slugs', () {
    final key = 'AaB_' * 8;
    for (final value in [
      key,
      'n.chat/private/$key',
      'kumaanime://join/private/$key',
      'kumaanime://chat?id=private/$key',
      'kumaanime://join?token=$key',
      'https://n.chat/private/$key/',
    ]) {
      final result = SpaceLink.parse(value)!;
      expect(result.key, key);
      expect(result.isPrivate, isTrue);
    }
    final slug = SpaceLink.parse('https://n.chat/$key')!;
    expect(slug.key, key.toLowerCase());
    expect(slug.isPrivate, isFalse);
    for (final bad in [
      'https://n.chat.invalid/test',
      'https://other@n.chat/test',
      '//n.chat/test',
      'n.chat/private/a/b',
      'kumaanime://ref/test',
      'n.chat/folder/f',
    ]) {
      expect(SpaceLink.parse(bad), isNull, reason: bad);
    }
  });

  test('room cache retains role styling, privacy and activity but never a bearer link', () {
    final room = Conversation.fromMap({
      'participants': ['a', 'b'],
      'ownerId': 'a',
      'kind': 'community',
      'title': 'Manga',
      'privateToken': 'sensitive',
      'inviteToken': 't_${'a' * 32}',
      'memberRoles': {'b': 'curator'},
      'customRoles': {
        'curator': {
          'badge': 'Host',
          'permissions': ['channels', 'transfer'],
        },
      },
      'bannerUrl': 'https://example.org/cover.webp',
      'verification': true,
      'mutedMembers': ['b'],
      'lastBoardAt': '2026-01-02T00:00:00Z',
    }, 'room');
    expect(room.targeted, isTrue);
    final restored = Conversation.fromMap(room.toMap(), room.id);
    expect(restored.inviteToken, isEmpty);
    expect(restored.privateToken, isEmpty);
    expect(restored.permits('b', 'channels'), isTrue);
    expect(restored.permits('b', 'transfer'), isFalse);
    expect(restored.permits('c', 'channels'), isFalse);
    expect(restored.customRoles['curator']?['badge'], 'Host');
    expect(restored.lastBoardAt, DateTime.utc(2026, 1, 2));
    expect(restored.banner, 'https://example.org/cover.webp');
    expect(restored.mutedMembers, ['b']);
    expect(restored.verification, isTrue);
  });

  test('anonymous multiple choice uses server counts, a personal receipt, and legacy voice files stay playable', () {
    final poll = NChatPollData.fromRaw({
      'options': ['Sat', 'Sun'],
      'multiple': true,
      'counts': [3, 4],
      'voters': 5,
    }, null)!;
    expect(poll.revealsResultsTo('viewer'), isFalse);
    final mine = poll.withPicks('viewer', ['0', '1']);
    expect(mine.isPicked('viewer', 0), isTrue);
    expect(mine.revealsResultsTo('other'), isFalse);
    expect(mine.shareFor(1), .8);
    expect(mine.voterCount, 5);
    const files = [
      ChatMessage(
        id: 'voice',
        senderId: 'a',
        type: MessageType.file,
        mediaUrl: 'https://example.org/voice.m4a',
        extras: {'subtype': 'voice'},
      ),
    ];
    expect(
      sharedAttachments(
        files,
        SpaceMediaTab.voice,
        'me',
        null,
      ).single.message.id,
      'voice',
    );
    expect(sharedAttachments(files, SpaceMediaTab.files, 'me', null), isEmpty);
  });

  test(
    'World summary omits membership ids and rejects invalid building levels',
    () {
      const hall = {
        'name': 'Guild',
        'tag': 'GDL',
        'stage': 2,
        'xp': 43,
        'level': 1,
        'reputation': 150,
        'materials': 13,
      };
      expect(
        worldClan({
          ...hall,
          'uid': 'private',
          'members': ['abc'],
        }),
        hall,
      );
      for (final stage in [-1, 6, 1.5]) {
        expect(worldClan({...hall, 'stage': stage}), isNull);
      }
    },
  );

  testWidgets(
    'Guild requires rank and supplies; large type and narrow screens retain both actions',
    (tester) async {
      final oldTheme = appTheme;
      final settings = currentUserSettings;
      addTearDown(() {
        appTheme = oldTheme;
        currentUserSettings = settings;
        tester.view.reset();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      currentUserSettings = SettingsModal(darkMode: true, reduceMotion: true);
      appTheme = AppColors.dark;
      var donations = 0;
      final builds = <(int, int)>[];
      Widget hall(bool allowed, int stock, {GuildAction? pending}) =>
          MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(2),
                  disableAnimations: true,
                ),
                child: SingleChildScrollView(
                  child: GuildHallPanel(
                    day: 1,
                    data: {'stage': 1, 'materials': stock, 'nextCost': 25},
                    supplies: 4,
                    donated: 7,
                    canBuild: allowed,
                    pending: pending,
                    donate: () => donations++,
                    buildStage: (stage, cost) => builds.add((stage, cost)),
                  ),
                ),
              ),
            ),
          );
      await tester.pumpWidget(hall(false, 25));
      expect(find.text('Build stage 2'), findsNothing);
      await tester.tap(find.text('Donate supplies'));
      expect(donations, 1);
      await tester.pumpWidget(hall(true, 24));
      await tester.ensureVisible(find.text('Build stage 2'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.text('Build stage 2')),
        isSemantics(isButton: true, hasEnabledState: true, isEnabled: false),
      );
      await tester.tap(find.text('Build stage 2'));
      expect(builds, isEmpty);
      for (final action in GuildAction.values) {
        await tester.pumpWidget(hall(true, 25, pending: action));
        for (final label in ['Donate supplies', 'Build stage 2']) {
          final target = find.text(label);
          await tester.ensureVisible(target);
          await tester.pump();
          expect(target.hitTestable(), findsOneWidget);
          await tester.tap(target);
        }
        expect(donations, 1);
        expect(builds, isEmpty);
      }
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpWidget(hall(true, 25));
      await tester.ensureVisible(find.text('Build stage 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Build stage 2'));
      expect(builds, [(1, 25)]);
      expect(tester.takeException(), isNull);
    },
  );
}
