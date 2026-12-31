import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nova_together/presentation/premium/together_offer.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'nova_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await loadNovaFonts();
    await (FontLoader('Inter')
          ..addFont(rootBundle.load('lib/assets/fonts/Inter-Regular.ttf'))
          ..addFont(rootBundle.load('lib/assets/fonts/Inter-Bold.ttf')))
        .load();
  });

  test('membership failures and network outages never become paywalls', () {
    expect(requiresTogetherPremium(const NovaMemberException('permission-denied', 'premium_required')), isTrue);
    for (final error in const [
      NovaMemberException('permission-denied', 'blocked'),
      NovaMemberException('unauthenticated', 'account_changed'),
      NovaMemberException('unavailable', 'premium_required'),
      FormatException('premium_required'),
    ]) {
      expect(requiresTogetherPremium(error), isFalse);
    }
  });

  for (final (language, size, scale, dark) in [
    ('en', const Size(375, 812), 1.0, true),
    ('id', const Size(812, 375), 1.7, false),
    ('id', const Size(320, 660), 2.0, true),
  ]) {
    testWidgets('Premium previews stay navigable at ${size.width} in $language', (tester) async {
      var checks = 0;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      final saved = currentUserSettings;
      final previous = appTheme;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        currentUserSettings = saved;
        appTheme = previous;
      });
      currentUserSettings = SettingsModal(darkMode: dark, reduceMotion: scale > 1);
      appTheme = dark ? AppColors.dark : AppColors.light;
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.build(appTheme, fontFamily: 'Inter'),
          locale: Locale(language),
          debugShowCheckedModeBanner: false,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [AppLocalizations.delegate, ...GlobalMaterialLocalizations.delegates],
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: scale > 1,
            ),
            child: child!,
          ),
          home: Builder(builder: (context) => Scaffold(
            appBar: FluentAppBar(title: AppLocalizations.of(context).ntEntryTitle),
            body: SafeArea(child: TogetherOffer(refresh: () => checks++)),
          )),
      ));
      await tester.pumpAndSettle();
      final loc = AppLocalizations.of(tester.element(find.byType(TogetherOffer)));
      expect(find.text(loc.ntEntryLock), findsOneWidget);
      await captureNova(tester, 'nova-entry-$language-${size.width.toInt()}');
      for (final (label, explanation) in [
        (loc.grTitle, loc.ntEntryCallsPreview),
        (loc.grPresent, loc.ntEntrySharePreview),
        (loc.ntEntryWatch, loc.ntEntryWatchPreview),
      ]) {
        final chip = find.text(label);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
        expect(find.text(explanation), findsOneWidget);
      }
      expect(checks, 0);
      final refresh = find.text(loc.ntEntryRefresh);
      await tester.scrollUntilVisible(refresh, 120, scrollable: find.byType(Scrollable).first);
      await tester.tap(refresh);
      await tester.pumpAndSettle();
      expect(checks, 1);
      expect(find.text(loc.ntEntryManage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
