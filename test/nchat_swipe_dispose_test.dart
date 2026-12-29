import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatBubbles.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';

/// Reproduces the crash from a real device log:
///   "Looking up a deactivated widget's ancestor is unsafe"
///   #8 _NChatSwipeToReplyState._spring (nchatBubbles.dart:435)
///   #10 _NChatSwipeToReplyState.dispose (nchatBubbles.dart:446)
///
/// The controller was `late final` with an inline initialiser, so a widget that
/// was disposed without ever being swiped had its controller CONSTRUCTED from
/// inside dispose(). createTicker then looked up an ancestor that was already
/// deactivated. These tests mount the widgets, never touch them, and unmount —
/// exactly the path that threw.
void main() {
  setUp(() {
    currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
    appTheme = AppColors.dark;
  });

  testWidgets('NChatSwipeToReply disposes cleanly when never swiped',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NChatSwipeToReply(
            onReply: () {},
            child: const Text('bubble'),
          ),
        ),
      ),
    );
    expect(find.text('bubble'), findsOneWidget);

    // Replace the whole subtree so the state is unmounted without any
    // interaction having created the ticker.
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('gone'))),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull,
        reason: 'disposing an untouched bubble must not build a ticker');
    expect(find.text('gone'), findsOneWidget);
  });

  testWidgets('a long list of untouched bubbles unmounts without throwing',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ListView.builder(
            itemCount: 30,
            itemBuilder: (context, i) => NChatSwipeToReply(
              onReply: () {},
              child: SizedBox(height: 40, child: Text('row $i')),
            ),
          ),
        ),
      ),
    );
    // Scrolling recycles offscreen children, which is how the real chat room
    // disposed bubbles that had never been swiped.
    await tester.fling(find.byType(ListView), const Offset(0, -600), 1200);
    await tester.pumpAndSettle();

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('done'))),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
  });

  testWidgets('NChatSwipeTile disposes cleanly when never swiped',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NChatSwipeTile(
            itemKey: const ValueKey('tile'),
            actions: const [],
            child: const SizedBox(height: 56, child: Text('tile')),
          ),
        ),
      ),
    );
    expect(find.text('tile'), findsOneWidget);

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('gone'))),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull,
        reason: 'disposing an untouched tile must not build a ticker');
  });

  testWidgets('swiping still works after the dispose fix', (tester) async {
    var replied = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NChatSwipeToReply(
            onReply: () => replied = true,
            child: const SizedBox(
              height: 60,
              width: 300,
              child: Text('swipe me'),
            ),
          ),
        ),
      ),
    );

    // Drive the gesture in steps: a single drag() loses the initial drag slop,
    // which can land under the 64px trigger.
    final gesture = await tester.startGesture(tester.getCenter(find.text('swipe me')));
    for (var i = 0; i < 12; i++) {
      await gesture.moveBy(const Offset(12, 0));
      await tester.pump();
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(replied, true, reason: 'the gesture must still fire a reply');
    expect(tester.takeException(), isNull);
  });
}
