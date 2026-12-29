import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/communities/board/ballot.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('a changed vote is sent once, and live closure disables all choices', (tester) async {
    final sent = <int>[];
    Widget ballot({required bool closed, required int selected}) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: true, textScaler: const TextScaler.linear(2)),
            child: Center(
              child: SizedBox(
                width: 300,
                child: BoardBallot(
                  options: const ['Saturday evening', 'Sunday morning'],
                  votes: const [18, 52],
                  selected: selected,
                  closed: closed,
                  onVote: sent.add,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(ballot(closed: false, selected: 0));
    await tester.tap(find.text('Saturday evening'));
    await tester.tap(find.text('Sunday morning'));
    expect(sent, [1]);
    await tester.pumpWidget(ballot(closed: true, selected: 1));
    await tester.tap(find.text('Saturday evening'));
    expect(sent, [1]);
    expect(find.text('Final results · 70 votes'), findsOneWidget);
  });
}
