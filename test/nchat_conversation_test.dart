import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/conversation.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true);
    appTheme = AppColors.dark;
  });
  tearDown(() => currentUserSettings = null);

  test('reverse timeline never joins across unread, date or service rows', () {
    ChatMessage message(
      int minute, {
      String sender = 'peer',
      bool event = false,
    }) => ChatMessage(
      id: '$minute',
      senderId: sender,
      createdAt: DateTime(2026, 10, 17, 0, minute),
      extras: event ? const {'eventKind': 'joined'} : const {},
    );
    final rows = [
      message(9, sender: 'me'),
      message(8),
      message(7),
      message(6),
      message(5, event: true),
      message(4),
      message(1),
      message(-1),
    ];
    final anchor = ConversationLayout.firstUnread(rows, 'me', 2);
    expect(anchor, '7');
    final layout = ConversationLayout(rows, anchor);
    expect(layout.joinedBelow(1), isFalse);
    expect(layout.joinedBelow(2), isTrue);
    expect(layout.joinedBelow(3), isFalse);
    expect(layout.joinedBelow(4), isFalse);
    expect(layout.joinedBelow(5), isFalse);
    expect(layout.joinedBelow(6), isFalse);
    expect(layout.joinedBelow(7), isFalse);
    expect(layout.showsDate(6), isTrue);
    expect(layout.showsDate(5), isFalse);
    expect(layout.continuesSender(0), isFalse); // different sender
    expect(layout.continuesSender(1), isTrue);
    expect(layout.continuesSender(2), isFalse); // unread divider
    expect(layout.continuesSender(3), isFalse); // event
    expect(layout.continuesSender(4), isFalse);
    expect(layout.continuesSender(5), isTrue); // split tails, one author
    expect(layout.continuesSender(6), isFalse); // date divider
    expect(layout.continuesSender(7), isFalse); // oldest row
  });

  Widget app(Widget body, {double scale = 1, bool reduced = false}) =>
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
            disableAnimations: reduced,
            textScaler: TextScaler.linear(scale),
          ),
          child: child!,
        ),
        home: Scaffold(resizeToAvoidBottomInset: false, body: body),
      );

  void phone(WidgetTester tester, Size size) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
  }

  for (final hz in [60, 120]) {
    testWidgets(
      'IME and picker share one slot at $hz Hz; picker search keeps focus',
      (tester) async {
        phone(tester, const Size(375, 812));
        final open = ValueNotifier(false);
        final text = TextEditingController(text: 'Draft');
        final focus = FocusNode();
        addTearDown(open.dispose);
        addTearDown(text.dispose);
        addTearDown(focus.dispose);
        await tester.pumpWidget(
          app(
            ValueListenableBuilder<bool>(
              valueListenable: open,
              builder: (context, visible, _) => ChatViewport(
                timeline: ListView(
                  reverse: true,
                  children: const [Text('Latest')],
                ),
                footer: NChatMessageComposer(
                  controller: text,
                  hint: 'Message',
                  onSend: (_) {},
                  onSticker: () => open.value = true,
                ),
                panel: visible
                    ? Material(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: TextField(focusNode: focus),
                        ),
                      )
                    : null,
              ),
            ),
          ),
        );
        await tester.tap(find.byType(TextField));
        final frame = Duration(microseconds: (1000000 / hz).round());
        for (var n = 1; n <= 6; n++) {
          tester.view.viewInsets = FakeViewPadding(bottom: 50.0 * n);
          await tester.pump(frame);
          expect(
            tester.getBottomLeft(find.byType(NChatMessageComposer)).dy,
            closeTo(812 - 50.0 * n, .5),
          );
        }
        await tester.tap(find.byTooltip('Emoji'));
        await tester.pump();
        for (var n = 5; n >= 0; n--) {
          tester.view.viewInsets = FakeViewPadding(bottom: 50.0 * n);
          await tester.pump(frame);
          final y = tester.getBottomLeft(find.byType(NChatMessageComposer)).dy;
          expect(y, inInclusiveRange(470, 513));
        }
        await tester.pump(const Duration(milliseconds: 300));
        expect(text.text, 'Draft');
        expect(
          tester.getBottomLeft(find.text('Latest')).dy,
          lessThanOrEqualTo(tester.getTopLeft(find.byType(NChatMessageComposer)).dy),
        );
        await tester.tap(find.byType(TextField).last);
        await tester.pump();
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        await tester.pump(frame);
        expect(focus.hasFocus, isTrue);
        expect(
          tester.getBottomLeft(find.byType(TextField).last).dy,
          lessThanOrEqualTo(512),
        );
        await tester.tap(find.byType(TextField).first);
        open.value = false;
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.byType(TextField), findsOneWidget);
        expect(text.text, 'Draft');
        expect(
          tester.getBottomLeft(find.byType(NChatMessageComposer)).dy,
          closeTo(512, .5),
        );
      },
    );
  }

  testWidgets(
    'long-press menu actions stay reachable above keyboard on a short display',
    (tester) async {
      phone(tester, const Size(640, 375));
      tester.view.viewInsets = const FakeViewPadding(bottom: 144);
      var replied = false;
      var reacted = false;
      await tester.pumpWidget(
        app(
          Builder(
            builder: (context) {
              const preview = NChatBubble(
                message: ChatMessage(id: 'msg', senderId: 'u', text: 'Preview'),
                mine: false,
                delivery: NChatDelivery.sent,
              );
              return GestureDetector(
                onLongPress: () => Navigator.of(context).push(
                  ChatMessageMenu(
                    anchor: const Rect.fromLTWH(4, 160, 632, 56),
                    mine: false,
                    barrierLabel: 'Close',
                    onSelected: (action) => action.onTap(),
                    reduced: true,
                    bubble: preview,
                    reactions: (overlay) => NChatReactionBar(
                      emojis: const ['\u{1F44D}'],
                      onPick: (_) {
                        reacted = true;
                        Navigator.pop(overlay);
                      },
                      onMore: () => fail('Unexpected more reactions'),
                    ),
                    actions: [
                      FluentMenuEntry(
                        icon: AppIcons.copy01,
                        label: 'Copy',
                        onTap: () => fail('Unexpected copy'),
                      ),
                      FluentMenuEntry(
                        icon: AppIcons.arrowTurnBackward,
                        label: 'Reply',
                        onTap: () => replied = true,
                      ),
                    ],
                  ),
                ),
                child: const Center(child: Text('Open')),
              );
            },
          ),
          scale: 2,
          reduced: true,
        ),
      );
      await tester.longPress(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('\u{1F44D}')));
      await tester.pumpAndSettle();
      expect(reacted, isTrue);
      expect(find.text('Reply'), findsNothing);
      await tester.longPress(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Reply'));
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.text('Reply')).dy,
        lessThanOrEqualTo(231),
      );
      await tester.tap(find.text('Reply'));
      await tester.pumpAndSettle();
      expect(replied, isTrue);
      expect(find.text('Preview'), findsNothing);
    },
  );

  testWidgets(
    'a signed-out visitor cannot open member search or media from a cached group',
    (tester) async {
      phone(tester, const Size(320, 640));
      await tester.pumpWidget(
        app(
          const AndroidGroupInfoPage(
            conversation: Conversation(
              id: 'group',
              participants: ['a', 'b'],
              kind: 'group',
              name: 'Watch party',
              publicSlug: 'watch-party',
              visibility: 'public',
            ),
          ),
          scale: 1.5,
          reduced: true,
        ),
      );
      await tester.pumpAndSettle();
      final loc = lookupAppLocalizations(const Locale('en'));
      expect(find.text(loc.roomUnavailable), findsOneWidget);
      expect(find.text(loc.ncMedia), findsNothing);
      expect(find.text(loc.ncSearchMembers), findsNothing);
      expect(find.text('Watch party'), findsNothing);
    },
  );
}
