import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/ui/models/widgets/player/watchGestureFeedback.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('an earlier skip never clears a newer level or seek preview', (tester) async {
    final feedback = WatchGestureFeedback();
    addTearDown(feedback.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: WatchGestureIndicator(feedback: feedback)),
    ));
    feedback.skip(forward: true);
    await tester.pump();
    expect(find.byIcon(Icons.fast_forward_rounded), findsOneWidget);
    feedback.level(volume: .42);
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('42%'), findsOneWidget);
    feedback.seekMs = 64000;
    await tester.pump(const Duration(milliseconds: 1500));
    expect(find.text('01:04'), findsOneWidget);
    feedback.seekMs = null;
    await tester.pump();
    expect(find.text('42%'), findsNothing);
    feedback.level(brightness: .7);
    feedback.reset();
    await tester.pump();
    expect(find.byIcon(Icons.light_mode_rounded), findsNothing);
  });
}
