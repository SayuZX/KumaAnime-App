import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/home/widgets/conversation_list.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';

void main() {
  Widget compactInbox(Widget child, {double scale = 1}) {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
    appTheme = AppColors.dark;
    return MaterialApp(
      locale: const Locale('id'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates,
      ],
      home: Scaffold(
        body: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 640),
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: SizedBox(width: 320, child: child),
        ),
      ),
    );
  }

  testWidgets('pin handles leave the full preview width on small phones', (
    tester,
  ) async {
    const rooms = [
      Conversation(id: 'first', participants: ['me']),
      Conversation(id: 'second', participants: ['me']),
    ];
    await tester.pumpWidget(
      compactInbox(
        CustomScrollView(
          slivers: [
            ConversationList(
              rows: rooms,
              pinned: rooms.length,
              onReorder: (_, _, _) {},
              builder: (room) => (
                revision: room,
                build: () => NChatConversationTile(
                  name: room.id,
                  preview: 'Preview ${room.id}',
                  time: '12/12/2026',
                  pinned: true,
                  verified: true,
                  mentioned: true,
                  unread: 125,
                  onTap: () {},
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final preview = tester.getRect(find.text('Preview first'));
    final time = tester.getRect(find.text('12/12/2026').first);
    final handle = tester.getRect(
      find.byType(ReorderableDelayedDragStartListener).first,
    );
    expect(time.top, greaterThanOrEqualTo(preview.bottom));
    expect(time.left, preview.left);
    expect(time.right, lessThanOrEqualTo(handle.left));
    expect(find.text('99+'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('scaled loading rows align with the conversation text column', (
    tester,
  ) async {
    await tester.pumpWidget(
      compactInbox(
        Column(
          children: [
            const NChatInboxSkeleton(rows: 1),
            NChatConversationTile(
              name: 'Nara',
              preview: 'Pagi',
              time: '09:10',
              onTap: () {},
            ),
          ],
        ),
        scale: 2,
      ),
    );
    final avatar = tester.getRect(find.byType(ShimmerCircle));
    final bars = tester.widgetList<ShimmerBox>(find.byType(ShimmerBox));
    final textStart = tester.getTopLeft(find.text('Nara')).dx;
    for (final bar in bars) {
      expect(tester.getTopLeft(find.byWidget(bar)).dx, textStart);
    }
    expect(avatar.right, lessThan(textStart));
    final metadata = tester.getRect(find.byType(ShimmerBox).last);
    final preview = tester.getRect(find.byType(ShimmerBox).at(1));
    expect(metadata.top, greaterThan(preview.bottom));
    expect(tester.takeException(), isNull);
  });

  test(
    'expired conversations never match old contents or leak mention badges',
    () {
      final room = Conversation(
        id: 'private',
        participants: const ['me', 'you'],
        lastMessage: 'private text',
        lastMentions: const ['me'],
        lastMessageExpiresAt: DateTime.utc(2001),
      );
      expect(
        nchatMatchesQuery(
          room,
          null,
          'private text',
          uid: 'me',
          showPreview: true,
        ),
        isFalse,
      );
      expect(room.lastMentions, isEmpty);
    },
  );

  testWidgets(
    'in-flight reorders, pinning and archive removals keep exactly one copy of every visible row',
    (tester) async {
      currentUserSettings = SettingsModal(darkMode: true, cardScale: 1);
      appTheme = AppColors.dark;
      const a = Conversation(id: 'a', participants: ['me']);
      const b = Conversation(id: 'b', participants: ['me']);
      const c = Conversation(id: 'c', participants: ['me']);
      final state = ValueNotifier((rows: [a, b, c], pins: 0));
      addTearDown(state.dispose);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: state,
              builder: (_, value, _) => CustomScrollView(
                slivers: [
                  ConversationList(
                    rows: value.rows,
                    pinned: value.pins,
                    builder: (room) => (
                      revision: room,
                      build: () =>
                          SizedBox(height: 72, child: Text('row-${room.id}')),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      state.value = (rows: [c, a, b], pins: 0);
      await tester.pump(const Duration(milliseconds: 32));
      state.value = (rows: [b, c, a], pins: 1);
      await tester.pump(const Duration(milliseconds: 32));
      state.value = (rows: [b, a], pins: 1);
      await tester.pumpAndSettle();
      expect(find.text('row-b'), findsOneWidget);
      expect(find.text('row-a'), findsOneWidget);
      expect(find.text('row-c'), findsNothing);
      expect(
        tester.getTopLeft(find.text('row-b')).dy,
        lessThan(tester.getTopLeft(find.text('row-a')).dy),
      );
      state.value = (rows: [a, b, c], pins: 0);
      await tester.pumpAndSettle();
      expect(find.text('row-c'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('row-a')).dy,
        lessThan(tester.getTopLeft(find.text('row-b')).dy),
      );
    },
  );
}
