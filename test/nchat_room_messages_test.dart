import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/controllers/conversation_layout.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/chat_room/widgets/message_list.dart';
import 'package:kumaanime/features/chat/widgets/chat_composer.dart';
import 'package:kumaanime/features/nchat/leaderboard/rank_repository.dart';
import 'package:kumaanime/features/nchat/leaderboard/rank_widgets.dart';
import 'package:kumaanime/features/nchat/models/mention.dart';
import 'package:kumaanime/features/nchat/widgets/room_members.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:kumaanime/features/nchat/widgets/room_pins.dart';
import 'package:kumaanime/features/nchat/widgets/room_search.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';
import 'package:material_ui/material_ui.dart';

Widget _screen(Widget child, {double width = 375, double scale = 1}) =>
    MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: true,
              textScaler: TextScaler.linear(scale),
            ),
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
  });

  const cards = {
    'a': {'username': 'Nia.K', 'nickname': 'Arum'},
    'b': {'username': 'bayu', 'nickname': 'Bayu'},
  };

  test(
    'completion respects UTF-16 caret, email, selection and punctuation',
    () {
      MentionToken? at(String text, [int? caret]) => MentionToken.at(
        TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: caret ?? text.length),
        ),
      );
      expect(at('name@nia.k'), isNull);
      expect(at('https://host/@nia'), isNull);
      expect(at('こんにちは@a'), isNull);
      expect(at('hello @nia '), isNull);
      expect(
        MentionToken.at(
          const TextEditingValue(
            text: '@nia',
            selection: TextSelection(baseOffset: 0, extentOffset: 2),
          ),
        ),
        isNull,
      );
      const prefix = '\u{10400} @N';
      const text = '${prefix}ia, hi';
      final token = at(text, prefix.length)!;
      expect(token.query, 'n');
      final inserted = token.complete(text, 'nia.k');
      expect(inserted.text, '\u{10400} @nia.k, hi');
      expect(inserted.selection.end, inserted.text.indexOf(','));
    },
  );

  test('only unambiguous current members are linked, never URLs or code', () {
    final directory = MentionDirectory({
      ...cards,
      'other': {'username': 'Bayu'},
    });
    const text =
        '@nia.k. @bayu name@nia.k `@nia.k` https://site/@nia.k n.chat/private/Token.';
    final gestures = <TapGestureRecognizer>[];
    addTearDown(() {
      for (final gesture in gestures) {
        gesture.dispose();
      }
    });
    final members = <String>[];
    final links = <String>[];
    final spans = nchatFormatSpans(
      text,
      const TextStyle(),
      mentions: directory.byHandle,
      onMention: members.add,
      onLink: links.add,
      recognizers: gestures,
    );
    for (final gesture in gestures) {
      gesture.onTap!();
    }
    expect(members, ['a']);
    expect(links, ['https://site/@nia.k', 'n.chat/private/Token']);
    expect(TextSpan(children: spans).toPlainText(), text.replaceAll('`', ''));
  });

  testWidgets(
    'mention picks canonical handle by nickname, retains focus and sends',
    (tester) async {
      final directory = ValueNotifier(MentionDirectory(cards));
      final input = TextEditingController();
      final focus = FocusNode();
      addTearDown(directory.dispose);
      addTearDown(input.dispose);
      addTearDown(focus.dispose);
      final changes = <String>[];
      final sends = <String>[];
      await tester.pumpWidget(
        _screen(
          NChatMessageComposer(
            controller: input,
            focusNode: focus,
            hint: 'Message',
            myUid: 'b',
            mentions: directory,
            onChanged: changes.add,
            onSend: sends.add,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'Hi @');
      await tester.pump();
      expect(find.text('@bayu'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Hi @ar');
      await tester.pump();
      final suggestion = tester.widget<NovaNameplate>(find.byType(NovaNameplate));
      expect(suggestion.uid, 'a');
      expect(suggestion.inChat, isFalse);
      await tester.tap(find.text('@nia.k'));
      await tester.pump();
      expect(input.text, 'Hi @nia.k ');
      expect(changes.last, input.text);
      expect(focus.hasFocus, isTrue);
      expect(find.text('@nia.k'), findsNothing);
      await tester.tap(find.byTooltip('Send'));
      await tester.pump();
      expect(sends, ['Hi @nia.k']);
    },
  );

  testWidgets('Enter completes a mention before send-on-enter can submit', (
    tester,
  ) async {
    final directory = ValueNotifier(MentionDirectory(cards));
    final input = TextEditingController();
    addTearDown(directory.dispose);
    addTearDown(input.dispose);
    final sent = <String>[];
    await tester.pumpWidget(
      _screen(
        NChatMessageComposer(
          controller: input,
          hint: 'Message',
          myUid: 'b',
          mentions: directory,
          sendOnEnter: true,
          onSend: sent.add,
        ),
      ),
    );
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Hello @ar');
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, isEmpty);
    expect(input.text, 'Hello @nia.k ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, ['Hello @nia.k']);
    await tester.enterText(find.byType(TextField), 'Again @ar');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(input.text, 'Again @nia.k ');
    expect(sent, ['Hello @nia.k']);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(sent, ['Hello @nia.k', 'Again @nia.k']);
  });

  testWidgets(
    'keyboard selection leaves text after the mention intact and Escape dismisses only the list',
    (tester) async {
      appTheme = AppColors.light;
      final directory = ValueNotifier(MentionDirectory(cards));
      final input = TextEditingController();
      final focus = FocusNode();
      addTearDown(directory.dispose);
      addTearDown(input.dispose);
      addTearDown(focus.dispose);
      await tester.pumpWidget(
        _screen(
          NChatMessageComposer(
            controller: input,
            focusNode: focus,
            hint: 'Message',
            myUid: 'c',
            mentions: directory,
            onSend: (_) => fail('Picking a member must not submit the message'),
          ),
          width: 700,
        ),
      );
      await tester.enterText(find.byType(TextField), '@ hello');
      input.selection = const TextSelection.collapsed(offset: 1);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      expect(input.text, '@bayu hello');
      expect(input.selection.end, 6);
      await tester.enterText(find.byType(TextField), '@ar');
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(focus.hasFocus, isTrue);
      expect(find.text('@nia.k'), findsNothing);
    },
  );

  testWidgets(
    'group sender badge and profile use live identity instead of stored role',
    (tester) async {
      final opened = <String>[];
      const room = Conversation(
        id: 'room',
        kind: 'group',
        participants: ['a', 'b'],
        memberRoles: {'a': 'host'},
        customRoles: {
          'host': {'name': 'Watch party', 'badge': 'HOST', 'color': '317FA3'},
        },
      );
      await tester.pumpWidget(
        _screen(
          Builder(
            builder: (context) => NChatBubble(
              message: const ChatMessage(
                id: 'row',
                senderId: 'a',
                text: 'Hey @bayu',
                extras: {'senderRole': 'Owner'},
              ),
              mine: false,
              delivery: NChatDelivery.sent,
              showSender: true,
              senderName: 'Arum',
              roomSender: RoomSender.resolve(room, 'a', const {
                'clanTag': 'NOV',
              }, AppLocalizations.of(context)),
              mentions: MentionDirectory(cards).byHandle,
              onProfile: opened.add,
            ),
          ),
          width: 320,
          scale: 1.6,
        ),
      );
      expect(find.text('HOST'), findsOneWidget);
      expect(find.text('NOV'), findsOneWidget);
      expect(find.text('Owner'), findsNothing);
      await tester.tap(find.text('Arum'));
      await tester.pump();
      expect(opened, ['a']);
    },
  );

  testWidgets('clan and DM senders stay above a run through outbox handoff', (tester) async {
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const room = Conversation(
      id: 'group',
      kind: 'group',
      clanId: 'moon',
      participants: ['a', 'b'],
    );
    const card = {'clanId': 'moon', 'clanTag': 'LUN', 'clanRole': 'leader'};
    final time = DateTime(2026, 10, 17, 15);
    final pending = PendingText.fromMap({
      'id': 'third',
      'body': ChatMessage(id: 'third', senderId: 'a', text: 'Third', createdAt: time).toMap(),
      'name': '',
      'path': '',
      'duration': 0,
      'uploaded': '',
    });
    final rows = [
      ChatMessage(id: 'second', senderId: 'a', text: 'Second', createdAt: time),
      ChatMessage(id: 'first', senderId: 'a', text: 'First', createdAt: time.subtract(const Duration(minutes: 6))),
      ChatMessage(id: 'peer', senderId: 'b', text: 'Hi', createdAt: time.subtract(const Duration(minutes: 7))),
    ];
    Widget timeline({required bool group, required bool acknowledged}) {
      final messages = [if (acknowledged) pending.message, ...rows];
      final layout = ConversationLayout(messages, '');
      return _screen(Builder(builder: (context) {
        Widget bubble(ChatMessage message, bool continues) {
          final mine = message.senderId == 'a';
          return NChatBubble(
            message: message,
            mine: mine,
            senderName: mine ? 'Arum' : 'Bayu',
            roomSender: RoomSender.resolve(
              group ? room : const Conversation(id: 'dm', participants: ['a', 'b']),
              message.senderId,
              mine ? card : const {},
              AppLocalizations.of(context),
            ),
            showSender: !continues,
            delivery: NChatDelivery.sent,
          );
        }
        return NChatMessageList(
          room: room.id,
          owner: 'a',
          controller: scroll,
          messages: messages,
          pending: acknowledged ? const [] : [pending],
          loading: false,
          indexOf: (id) {
            final index = messages.indexWhere((m) => m.id == id);
            return index < 0 ? null : index;
          },
          pendingBuilder: (item, _, continues) => bubble(item.message, continues),
          builder: (index, _) => bubble(messages[index], layout.continuesSender(index)),
          signature: (index, _) => (group, layout.continuesSender(index)),
          removing: const {},
          anchors: {},
          unread: '',
          selecting: false,
        );
      }), width: 320, scale: 1.6);
    }
    for (final acknowledged in [false, true]) {
      await tester.pumpWidget(timeline(group: true, acknowledged: acknowledged));
      await tester.pumpAndSettle();
      expect(find.text('LUN'), findsOneWidget);
      final loc = AppLocalizations.of(tester.element(find.byType(NChatMessageList)));
      expect(find.byTooltip(loc.clanRoleLeader), findsOneWidget);
      expect(find.text('Arum'), findsOneWidget);
      expect(find.text('Bayu'), findsOneWidget);
      final plates = tester.widgetList<NovaNameplate>(find.byType(NovaNameplate));
      expect(plates.map((p) => (p.uid, p.chatEntryId)), unorderedEquals([('a', 'first'), ('b', 'peer')]));
      expect(plates.every((p) => p.inChat && p.animate), isTrue);
      final own = find.ancestor(of: find.text('Arum'), matching: find.byType(NovaNameplate));
      final surface = find.ancestor(of: find.text('First', findRichText: true), matching: find.byType(MessageBubbleSurface));
      expect(tester.getRect(own).bottom, lessThanOrEqualTo(tester.getRect(surface).top));
      expect(tester.getRect(own).right, lessThanOrEqualTo(tester.getRect(surface).right));
      expect(tester.getRect(own).overlaps(tester.getRect(find.text('LUN'))), isFalse);
      expect(find.byType(MessageBubbleSurface), findsNWidgets(4));
    }
    for (final acknowledged in [false, true]) {
      await tester.pumpWidget(timeline(group: false, acknowledged: acknowledged));
      await tester.pumpAndSettle();
      final plates = tester.widgetList<NovaNameplate>(find.byType(NovaNameplate));
      expect(plates.map((p) => (p.uid, p.chatEntryId)), unorderedEquals([('a', 'first'), ('b', 'peer')]));
      expect(find.text('Arum'), findsOneWidget);
      expect(find.text('Bayu'), findsOneWidget);
      expect(find.byType(MessageBubbleSurface), findsNWidgets(4));
      final loc = AppLocalizations.of(tester.element(find.byType(NChatMessageList)));
      expect(find.byTooltip(loc.clanRoleLeader), findsNothing);
    }
  });

  testWidgets('rank identity decorates players, never aggregate clan IDs', (tester) async {
    final entry = RankEntry({
      'id': 'member',
      'name': 'Arum',
      'level': 6,
      'position': 83,
      'value': 1250,
      'clanTag': 'LUN',
      'avatarVisible': false,
    });
    Widget tile(bool player) => _screen(NovaLeaderboardTile(
      entry: entry,
      user: player,
      digits: NumberFormat.decimalPattern('en'),
      onOpen: () {},
    ), width: 320, scale: 1.6);
    await tester.pumpWidget(tile(true));
    final plate = tester.widget<NovaNameplate>(find.byType(NovaNameplate));
    expect(plate.uid, entry.id);
    expect(plate.inChat, isFalse);
    expect(plate.animate, isFalse);
    expect(tester.widget<FluentAvatar>(find.byType(FluentAvatar)).userId, isNull);
    final loc = AppLocalizations.of(tester.element(find.byType(NovaLeaderboardTile)));
    expect(find.text(loc.ncLevel(6)), findsOneWidget);
    expect(find.text('#83'), findsOneWidget);
    await tester.pumpWidget(tile(false));
    expect(find.byType(NovaNameplate), findsNothing);
  });

  test('member replacements retire stale identities, heartbeats avoid row invalidation', () async {
    final streams = <StreamController<Map<String, Map<String, String>>>>[];
    final members = RoomMembers((ids) {
      final controller = StreamController<Map<String, Map<String, String>>>(
        sync: true,
      );
      streams.add(controller);
      return controller.stream;
    });
    addTearDown(() async {
      members.dispose();
      for (final stream in streams) {
        await stream.close();
      }
    });
    members.sync(['a', 'b'], active: true);
    streams.single.add(cards);
    final previous = members.directory.value;
    streams.single.add({
      ...cards,
      'a': {
        ...cards['a']!,
        'onlineUntil': DateTime.utc(2100).toIso8601String(),
      },
    });
    expect(members.online.value, 1);
    expect(identical(previous, members.directory.value), isTrue);
    streams.single.add({
      ...cards,
      'a': {'username': 'new_name', 'nickname': 'Renamed', 'avatar': 'new-photo'},
    });
    expect(members.directory.value.byHandle.containsKey('nia.k'), isFalse);
    expect(members.directory.value.matches('new_name', 'b').single.avatar, 'new-photo');
    streams.single.add({
      ...cards,
      'a': {'username': 'new_name', 'nickname': 'Renamed'},
    });
    expect(members.directory.value.matches('new_name', 'b').single.avatar, isEmpty);
    members.sync(['b'], active: true);
    expect(members.directory.value.byHandle, {'bayu': 'b'});
    expect(members.online.value, 0);
    expect(streams.first.hasListener, isFalse);
    members.sync(['b'], active: false);
    expect(streams.last.hasListener, isFalse);
  });

  test('limit posting and pinning independently while preserving discussion and direct pins', () {
    const participants = ['a', 'b'];
    const chat = Conversation(
      id: 'room',
      kind: 'community',
      participants: participants,
      mutedMembers: ['b'],
      moderators: ['a'],
    );
    expect(chat.canPostInRoom('b'), isFalse);
    expect(chat.canPinInRoom('b'), isFalse);
    expect(chat.canPinInRoom('a'), isTrue);
    expect(chat.canPinInRoom('former'), isFalse);
    const restricted = Conversation(
      id: 'r',
      kind: 'group',
      participants: participants,
      mutedMembers: ['b'],
      memberRoles: {'b': 'editor'},
      customRoles: {
        'editor': {
          'permissions': ['pin'],
        },
      },
    );
    expect(restricted.canPinInRoom('b'), isFalse);
    expect(
      const Conversation(
        id: 'dm',
        participants: participants,
      ).canPinInRoom('b'),
      isTrue,
    );
    expect(
      const Conversation(
        id: 'discussion_film',
        kind: 'group',
        participants: participants,
      ).canPinInRoom('b'),
      isTrue,
    );
    expect(
      const Conversation(
        id: 'channel',
        kind: 'channel',
        participants: participants,
      ).canPostInRoom('b'),
      isFalse,
    );
  });

  test('a late acknowledgement retires only the correct retry and never a peer echo', () {
    final outbox = RoomOutbox();
    PendingText send() =>
        PendingText(sender: 'a', text: 'same', reply: null, replyName: '');
    final first = send()..failed = true;
    final next = send();
    outbox.stage(first);
    outbox.stage(next);
    ChatMessage echo(String uid) => ChatMessage(
      id: 'server',
      senderId: uid,
      extras: {'clientMessageId': first.message.id},
    );
    outbox.acknowledge([echo('b')]);
    expect(outbox.contains(first), isTrue);
    outbox.acknowledge([echo('a')]);
    expect(outbox.contains(first), isFalse);
    expect(outbox.contains(next), isTrue);
  });

  test(
    'pinned windows filter cleared messages and honor unpins while subscribed',
    () async {
      final stream = StreamController<List<ChatMessage>>.broadcast(sync: true);
      final pins = RoomPins((_) => stream.stream);
      addTearDown(() async {
        pins.dispose();
        await stream.close();
      });
      final time = DateTime.utc(2025);
      pins.sync(['old', 'recent'], time, active: true);
      stream.add([
        ChatMessage(
          id: 'recent',
          senderId: 'a',
          createdAt: time.add(const Duration(seconds: 1)),
        ),
        ChatMessage(id: 'old', senderId: 'b', createdAt: time),
      ]);
      expect(pins.messages.single.id, 'recent');
      pins.sync(['old'], time, active: true);
      expect(pins.messages, isEmpty);
      pins.sync(['old'], time, active: false);
      expect(stream.hasListener, isFalse);
    },
  );

  testWidgets('search continues past a window without matches', (tester) async {
    final cursor = (time: DateTime.utc(2024), id: 'older');
    await tester.pumpWidget(
      _screen(
        RoomSearch(
          search: (query, after) async {
            if (after == null)
              return (rows: const <ChatMessage>[], next: cursor);
            expect(after, cursor);
            return (
              rows: [
                ChatMessage(id: 'id', senderId: 'x', text: 'found $query'),
              ],
              next: null,
            );
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'signal');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    final loc = AppLocalizations.of(tester.element(find.byType(RoomSearch)));
    await tester.tap(find.text(loc.loadMore));
    await tester.pumpAndSettle();
    expect(find.text('found signal'), findsOneWidget);
  });
}
