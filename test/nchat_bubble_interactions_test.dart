import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';

void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
  });

  Widget conversation(
    Widget child, {
    double width = 320,
    double scale = 1,
    bool rtl = false,
    bool reduce = false,
  }) => MaterialApp(
    locale: const Locale('id'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(
      body: Builder(
        builder: (context) => Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduce,
              textScaler: TextScaler.linear(scale),
            ),
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'a sender run names the author once and keeps both text edges aligned',
    (tester) async {
      NChatBubble bubble(String text, {required bool first}) => NChatBubble(
        message: ChatMessage(id: text, senderId: 'user', text: text),
        mine: false,
        delivery: NChatDelivery.sent,
        showSender: true,
        senderName: 'Arum',
        showTail: !first,
        joinedAbove: !first,
      );
      await tester.pumpWidget(
        conversation(
          Column(
            children: [
              bubble('Apa kabar?', first: true),
              bubble('Sudah di rumah?', first: false),
            ],
          ),
        ),
      );
      expect(find.text('Arum'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Apa kabar?', findRichText: true)).dx,
        tester.getTopLeft(find.text('Sudah di rumah?', findRichText: true)).dx,
      );
    },
  );

  testWidgets(
    'reaction taps stay independent of the message and keep the count accessible',
    (tester) async {
      final reacted = <String>[];
      const first = '\u{1f44d}';
      const second = '\u{1f44f}';
      await tester.pumpWidget(
        conversation(
          NChatBubble(
            message: const ChatMessage(
              id: 'message',
              senderId: 'user',
              text: 'Sip',
            ),
            mine: true,
            delivery: NChatDelivery.read,
            reactions: const {
              first: ['me', 'user'],
              second: ['user'],
            },
            myUid: 'me',
            onReactionTap: reacted.add,
            onTap: () => fail('A reaction should not select its message'),
          ),
          width: 220,
          scale: 2,
          reduce: true,
        ),
      );
      expect(find.bySemanticsLabel('$first 2'), findsOneWidget);
      expect(find.bySemanticsLabel('$second 1'), findsOneWidget);
      await tester.tap(find.text(second));
      await tester.tap(find.text(first));
      await tester.pumpAndSettle();
      expect(reacted, [second, first]);
    },
  );

  testWidgets('more reactions stays reachable while the picker scrolls', (
    tester,
  ) async {
    final picked = <String>[];
    const last = '\u{1f622}';
    await tester.pumpWidget(
      conversation(
        NChatReactionBar(
          emojis: const [
            '\u{1f44d}',
            '\u{1f44f}',
            '\u{1f604}',
            '\u{1f62e}',
            last,
          ],
          onPick: picked.add,
          onMore: () => picked.add('more'),
        ),
        width: 188,
        scale: 2,
      ),
    );
    final more = find.byTooltip('Reaksi lainnya');
    final original = tester.getCenter(more);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(-150, 0),
    );
    await tester.pumpAndSettle();
    expect(tester.getCenter(more), original);
    await tester.tap(find.text(last));
    await tester.tap(more);
    expect(picked, [last, 'more']);
  });

  testWidgets(
    'RTL reply disarms on reversal and returns to rest after sending once',
    (tester) async {
      var replies = 0;
      await tester.pumpWidget(
        conversation(
          NChatSwipeToReply(
            onReply: () => replies++,
            child: const SizedBox(height: 60, width: 300, child: Text('Balas')),
          ),
          rtl: true,
        ),
      );
      final text = find.text('Balas');
      final start = tester.getCenter(text);
      final gesture = await tester.startGesture(start);
      await gesture.moveBy(const Offset(-30, 0));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();
      expect(tester.getCenter(text).dx, lessThan(start.dx));
      await gesture.moveBy(const Offset(100, 0));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(replies, 0);
      await tester.drag(text, const Offset(-160, 0));
      await tester.pumpAndSettle();
      expect(replies, 1);
      expect(tester.getCenter(text), start);
    },
  );
}
