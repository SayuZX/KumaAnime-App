import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/communities/board/party.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Widget countdown(
    Duration left, {
    String locale = 'en',
    Brightness mode = Brightness.light,
  }) => MaterialApp(
    locale: Locale(locale),
    theme: ThemeData(brightness: mode),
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
            textScaler: const TextScaler.linear(2),
          ),
          child: Center(
            child: SizedBox(width: 300, child: PartyCountdown(remaining: left)),
          ),
        ),
      ),
    ),
  );

  testWidgets(
    'a fractional final second never shows zero before shared playback begins',
    (tester) async {
      await tester.pumpWidget(countdown(const Duration(milliseconds: 10)));
      expect(find.text('00:00:01'), findsOneWidget);
      await tester.pumpWidget(countdown(const Duration(milliseconds: -1)));
      expect(find.text('00:00:00'), findsOneWidget);
    },
  );

  testWidgets(
    'Indonesian countdown rolls over days, minutes and seconds without wrapping at midnight',
    (tester) async {
      await tester.pumpWidget(
        countdown(
          const Duration(
            hours: 26,
            minutes: 59,
            seconds: 59,
            milliseconds: 500,
          ),
          locale: 'id',
          mode: Brightness.dark,
        ),
      );
      expect(find.text('Pemutaran dimulai dalam'), findsOneWidget);
      expect(find.text('27:00:00'), findsOneWidget);
    },
  );
}
