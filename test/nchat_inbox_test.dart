import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/features/chat/inbox.dart';
import 'package:kumaanime/features/nchat/home/widgets/swipeable_conversation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/l10n/generated/app_localizations_en.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSearchPill.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  Widget host(Widget child, {TextDirection direction = TextDirection.ltr}) =>
      MaterialApp(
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
            child: Directionality(
              textDirection: direction,
              child: SizedBox(width: 320, child: child),
            ),
          ),
        ),
      );

  test('hidden presence does not expose a recent last-seen time', () {
    final loc = AppLocalizationsEn();
    final data = {
      'online': true,
      'lastSeen': DateTime.now(),
      'nchatPrefs': {'showOnline': false, 'showLastSeen': false},
    };
    expect(presenceLine(loc, data), isEmpty);
    expect(
      presenceLine(loc, {
        ...data,
        'nchatPrefs': {'showLastSeen': false},
      }),
      loc.msgOnline,
    );
  });

  test('contacts do not include a community member as a direct peer', () {
    const community = Conversation(
      id: 'anime',
      kind: 'community',
      participants: ['me', 'other'],
      name: 'Anime club',
    );
    expect(NChatInboxFilter.groups.matches(community, 0), isTrue);
    expect(NChatInboxFilter.contacts.matches(community, 0), isFalse);
    expect(NChatInboxFilter.unread.matches(community, 1), isTrue);
    expect(NChatInboxFilter.unread.matches(community, 0), isFalse);
  });

  test('inbox filtering cannot reveal a spoiler, including an unfinished multiline one', () {
    const chat = Conversation(
      id: 'dm',
      participants: ['me', 'other'],
      lastMessage: 'Episode ||ending|| \n||secret\nclue',
    );
    bool matches(String term) =>
        nchatMatchesQuery(chat, null, term, uid: 'me', showPreview: true);
    expect(matches('episode'), isTrue);
    expect(matches('ending'), isFalse);
    expect(matches('clue'), isFalse);
  });

  test('search folds handles without exposing cleared or hidden previews', () {
    final sent = DateTime(2026, 1, 5);
    final chat = Conversation(
      id: 'dm',
      participants: const ['me', 'other'],
      lastMessage: 'Private message',
      lastMessageAt: sent,
      clearedAt: {'me': sent},
    );
    bool matches(String query, String uid, {bool preview = true}) =>
        nchatMatchesQuery(
          chat,
          const {'nickname': 'Ari', 'username': 'MoonLight'},
          nchatSearchQuery(query).toLowerCase(),
          uid: uid,
          showPreview: preview,
        );
    expect(matches('  @MOON ', 'me', preview: false), isTrue);
    expect(matches('private', 'me'), isFalse);
    expect(matches('private', 'other', preview: false), isFalse);
    expect(matches('private', 'other'), isTrue);
  });

  test(
    'timestamps use local calendar days across midnight and New Year',
    () async {
      await initializeDateFormatting('en');
      final loc = AppLocalizationsEn();
      final now = DateTime(2026, 1, 1, 0, 3);
      String label(DateTime date) =>
          conversationTimeLabel(loc, date.toUtc(), now: now);
      expect(label(DateTime(2025, 12, 31, 23, 59)), 'Yesterday');
      expect(label(DateTime(2025, 12, 30)), 'Tue');
      expect(label(DateTime(2025, 12, 25, 23)), '12/25/2025');
      expect(label(DateTime(2026, 1, 1, 0, 1)), '00:01');
    },
  );

  testWidgets('a scrolled inbox keeps search, filter and archive reachable', (
    tester,
  ) async {
    final controller = TextEditingController();
    final scroll = ScrollController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    addTearDown(focus.dispose);
    var filter = NChatInboxFilter.all;
    var archived = false;
    final queries = <String>[];
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, update) {
            return NChatInboxView(
              header: const Text('Messages'),
              scroll: scroll,
              controller: controller,
              focusNode: focus,
              onChanged: queries.add,
              selected: filter,
              unread: 3,
              onSelected: (next) => update(() => filter = next),
              onArchive: () => archived = true,
              slivers: [
                SliverList.builder(
                  itemCount: 50,
                  itemBuilder: (_, index) =>
                      SizedBox(height: 80, child: Text('Chat $index')),
                ),
              ],
            );
          },
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'aria');
    await tester.pump();
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -380));
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isFalse);
    expect(scroll.offset, greaterThan(0));
    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(queries, ['aria', '']);
    expect(controller.text, isEmpty);
    await tester.ensureVisible(find.text('Unread (3)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unread (3)'));
    await tester.pumpAndSettle();
    expect(filter, NChatInboxFilter.unread);
    expect(find.text('Archived'), findsNothing);
    await tester.ensureVisible(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archived'));
    await tester.pumpAndSettle();
    expect(archived, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a landscape keyboard keeps focus and the first result visible', (
    tester,
  ) async {
    final height = ValueNotifier<double>(460);
    final controller = TextEditingController();
    final focus = FocusNode();
    final scroll = ScrollController();
    addTearDown(height.dispose);
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      host(
        ValueListenableBuilder<double>(
          valueListenable: height,
          builder: (_, available, child) =>
              SizedBox(height: available, child: child),
          child: NChatInboxView(
            header: const SizedBox(height: 56, child: Text('Messages')),
            controller: controller,
            scroll: scroll,
            focusNode: focus,
            onChanged: (_) {},
            selected: NChatInboxFilter.all,
            onSelected: (_) {},
            onArchive: () {},
            unread: 0,
            slivers: const [SliverToBoxAdapter(child: Text('Aria'))],
          ),
        ),
      ),
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(focus.hasFocus, isTrue);
    await tester.enterText(find.byType(TextField), 'ari');
    height.value = 128;
    await tester.pumpAndSettle();
    expect(focus.hasFocus, isTrue);
    expect(controller.text, 'ari');
    expect(tester.getBottomLeft(find.text('Aria')).dy, lessThanOrEqualTo(128));
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced-motion navigation returns to the same search query', (
    tester,
  ) async {
    final controller = TextEditingController(text: 'Aria');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => Column(
            children: [
              NChatSearchPill(
                controller: controller,
                focusNode: focus,
                hint: 'Search',
                onChanged: (_) {},
              ),
              TextButton(
                onPressed: () => NChatRoutes.push<void>(
                  context,
                  const Scaffold(body: Text('Thread')),
                ),
                child: const Text('Open'),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Thread'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Aria'), findsOneWidget);
  });

  testWidgets('clearing a search immediately invalidates the old input', (
    tester,
  ) async {
    final controller = TextEditingController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final queries = <String>[];
    await tester.pumpWidget(
      host(
        NChatSearchPill(
          controller: controller,
          focusNode: focus,
          hint: 'Search',
          onChanged: queries.add,
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'aria');
    await tester.pump();
    expect(queries, ['aria']);
    await tester.tap(find.byType(IconButton));
    await tester.pump(const Duration(milliseconds: 450));
    expect(queries, ['aria', '']);
    expect(controller.text, isEmpty);
  });

  test(
    'favorites survive archive edits and never leak across accounts',
    () async {
      final box = await Hive.openBox('inbox_favorites', bytes: Uint8List(0));
      addTearDown(box.close);
      final inbox = InboxFavorites(box, 'first')..reload();
      final archive = InboxFavorites(box, 'first')..reload();
      final other = InboxFavorites(box, 'second')..reload();
      const chat = Conversation(id: 'a', participants: ['first', 'someone']);
      const group = Conversation(
        id: 'b',
        kind: 'group',
        participants: ['first', 'someone'],
      );
      bool matches(Conversation c, InboxFavorites prefs) =>
          NChatInboxFilter.favorites.matches(c, 0, favorites: prefs.ids);
      await inbox.set(chat.id, true);
      await archive.set(group.id, true);
      inbox.reload();
      other.reload();
      expect(matches(chat, inbox), isTrue);
      expect(matches(group, inbox), isTrue);
      expect(matches(group, other), isFalse);
      await archive.set(chat.id, false);
      final reopened = InboxFavorites(box, 'first')..reload();
      expect(matches(chat, reopened), isFalse);
      expect(matches(group, reopened), isTrue);
    },
  );

  testWidgets('filters and folders preserve the query and support large text', (
    tester,
  ) async {
    final controller = TextEditingController();
    final scroll = ScrollController();
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(scroll.dispose);
    addTearDown(focus.dispose);
    var filter = NChatInboxFilter.all;
    String? folder;
    await tester.pumpWidget(
      host(
        StatefulBuilder(
          builder: (context, update) => NChatInboxView(
            header: const Text('Chats'),
            scroll: scroll,
            controller: controller,
            focusNode: focus,
            onChanged: (_) {},
            selected: filter,
            folders: const [NChatFolder(id: 'work', name: 'Work')],
            folderId: folder,
            onFolder: (id) => update(() => folder = id),
            onSelected: (next) => update(() {
              filter = next;
              folder = null;
            }),
            onArchive: () {},
            unread: 0,
            slivers: const [],
          ),
        ),
      ),
    );
    await tester.enterText(find.byType(TextField), 'ari');
    await tester.pump();
    Future<void> choose(String label) async {
      await tester.ensureVisible(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await choose('Groups');
    expect(filter, NChatInboxFilter.groups);
    await choose('Favorites');
    expect(filter, NChatInboxFilter.favorites);
    await choose('Channels');
    expect(filter, NChatInboxFilter.channels);
    await choose('Work');
    expect(folder, 'work');
    expect(controller.text, 'ari');
    expect(focus.hasFocus, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'short and full gestures snap back; deletion always requires confirmation',
    (tester) async {
      final actions = <String>[];
      Widget row() => host(
        InboxActions(
          id: 'chat',
          pinned: false,
          muted: false,
          unread: false,
          archived: false,
          favorite: false,
          onRead: () => actions.add('read'),
          onPin: () => actions.add('pin'),
          onMute: () => actions.add('mute'),
          onArchive: () => actions.add('archive'),
          onDelete: () => actions.add('delete'),
          onFavorite: () => actions.add('favorite'),
          builder: (menu) => NChatConversationTile(
            name: 'Aria',
            preview: 'Hello',
            time: '11:00',
            onTap: () => actions.add('open'),
            onLongPressAt: menu,
          ),
        ),
      );
      await tester.pumpWidget(row());
      for (final dx in [104.0, 228.0, -104.0, -228.0]) {
        await tester.drag(find.byType(SwipeableConversation), Offset(dx, 0));
        await tester.pumpAndSettle();
      }
      expect(actions, ['read', 'pin', 'archive', 'mute']);
      Future<void> delete() async {
        await tester.longPress(find.byType(NChatConversationTile));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Delete'));
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
      }

      await delete();
      expect(find.text('Delete chat'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(actions, ['read', 'pin', 'archive', 'mute']);
      await delete();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(actions, ['read', 'pin', 'archive', 'mute', 'delete']);
      await tester.longPress(find.byType(NChatConversationTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add to favorites'));
      await tester.pumpAndSettle();
      expect(actions.last, 'favorite');
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'RTL gestures mirror both thresholds without committing on cancellation',
    (tester) async {
      final actions = <String>[];
      await tester.pumpWidget(
        host(
          InboxActions(
            id: 'room',
            unread: true,
            pinned: true,
            muted: true,
            archived: true,
            favorite: false,
            onRead: () => actions.add('read'),
            onPin: () => actions.add('unpin'),
            onArchive: () => actions.add('unarchive'),
            onMute: () => actions.add('unmute'),
            onDelete: () => fail('No destructive swipe'),
            onFavorite: () => fail('Unexpected action'),
            builder: (_) => const SizedBox(width: 320, height: 80),
          ),
          direction: TextDirection.rtl,
        ),
      );
      final tile = find.byType(SwipeableConversation);
      final gesture = await tester.startGesture(tester.getCenter(tile));
      await gesture.moveBy(const Offset(220, 0));
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(actions, isEmpty);
      for (final dx in [-108.0, -230.0, 108.0, 230.0]) {
        await tester.drag(tile, Offset(dx, 0));
        await tester.pumpAndSettle();
      }
      expect(actions, ['read', 'unpin', 'unarchive', 'unmute']);
    },
  );

  testWidgets(
    'a new row closes the previous rail without committing an action',
    (tester) async {
      final actions = <String>[];
      Widget tile(String id) => NChatSwipeTile(
        itemKey: ValueKey(id),
        actions: [
          NChatSwipeAction(
            icon: AppIcons.archive,
            label: 'Archive $id',
            tint: Colors.blue,
            onTap: () => actions.add(id),
          ),
        ],
        child: SizedBox(width: 320, height: 80, child: Text(id)),
      );
      await tester.pumpWidget(
        host(Column(children: [tile('first'), tile('second')])),
      );
      await tester.drag(
        find.byType(NChatSwipeTile).first,
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Archive first'), findsOneWidget);
      await tester.drag(
        find.byType(NChatSwipeTile).last,
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      expect(find.text('Archive first'), findsNothing);
      expect(find.text('Archive second'), findsOneWidget);
      expect(actions, isEmpty);
      await tester.tap(find.text('Archive second'));
      await tester.pump();
      expect(actions, ['second']);
    },
  );

  testWidgets('a small drag snaps back without opening a destructive action', (
    tester,
  ) async {
    var opens = 0;
    await tester.pumpWidget(
      host(
        NChatSwipeTile(
          itemKey: const ValueKey('chat'),
          actions: [
            NChatSwipeAction(
              icon: AppIcons.delete02,
              label: 'Delete',
              tint: Colors.red,
              onTap: () => fail('Delete must never run on drag'),
            ),
          ],
          child: SizedBox(
            height: 72,
            width: 320,
            child: TextButton(
              onPressed: () => opens++,
              child: const Text('Aria'),
            ),
          ),
        ),
      ),
    );
    await tester.timedDrag(
      find.text('Aria'),
      const Offset(-42, 0),
      const Duration(milliseconds: 450),
    );
    await tester.pumpAndSettle();
    expect(find.text('Delete'), findsNothing);
    await tester.tap(find.text('Aria'));
    expect(opens, 1);
  });

  testWidgets('a long group role fits its narrow slot at large text sizes', (
    tester,
  ) async {
    await tester.pumpWidget(
      host(
        const Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 72,
            child: NChatRoleChip(
              label: 'Community moderator',
              color: Colors.green,
            ),
          ),
        ),
      ),
    );
    expect(tester.getSize(find.byType(NChatRoleChip)).width, 72);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a recycled row never exposes another chat’s archive action', (
    tester,
  ) async {
    final archived = <String>[];
    Widget row(String id) => host(
      NChatSwipeTile(
        itemKey: ValueKey(id),
        actions: [
          NChatSwipeAction(
            icon: AppIcons.archive,
            label: 'Archive',
            tint: Colors.amber,
            onTap: () => archived.add(id),
          ),
        ],
        child: SizedBox(height: 88, width: 320, child: Text(id)),
      ),
      direction: TextDirection.rtl,
    );
    await tester.pumpWidget(row('first'));
    await tester.drag(find.byType(NChatSwipeTile), const Offset(120, 0));
    await tester.pumpAndSettle();
    expect(find.text('Archive'), findsOneWidget);
    await tester.pumpWidget(row('second'));
    expect(find.text('Archive'), findsNothing);
    await tester.drag(find.byType(NChatSwipeTile), const Offset(120, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Archive'));
    await tester.pump();
    expect(archived, ['second']);
    expect(find.text('Archive'), findsNothing);
  });

  testWidgets(
    'scaled conversation keeps receipt, typing, unread and keyboard menu distinct',
    (tester) async {
      var menuOpens = 0;
      Widget row(NChatDelivery delivery, {bool typing = false}) => host(
        NChatConversationTile(
          name: 'The late night animation discussion club',
          time: '21:40',
          kind: NChatKind.group,
          preview: 'Latest episode',
          unread: 125,
          verified: true,
          clanTag: 'NOVA',
          muted: true,
          pinned: true,
          typing: typing,
          mine: true,
          delivery: delivery,
          onTap: () {},
          onLongPressAt: (_) => menuOpens++,
        ),
      );
      await tester.pumpWidget(row(NChatDelivery.delivered));
      expect(find.bySemanticsLabel(RegExp('Delivered')), findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('125 unread messages')),
        findsOneWidget,
      );
      await tester.pumpWidget(row(NChatDelivery.read));
      expect(find.bySemanticsLabel(RegExp('Delivered')), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Read')), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.f10);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      expect(menuOpens, 1);
      await tester.pumpWidget(row(NChatDelivery.read, typing: true));
      expect(find.text('Latest episode'), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Read')), findsNothing);
      expect(find.textContaining('typing'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
