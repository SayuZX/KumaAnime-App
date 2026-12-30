import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';
import 'package:kumaanime/features/policies/policies.dart';
import 'package:kumaanime/features/registration/components.dart';
import 'package:kumaanime/features/registration/verification_field.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

// Run on the dedicated test installation only. This exercises the application
// identity and the real catalog decoder, without media playback or OAuth.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  const locale = Locale('id');
  Widget app(Widget page) => MaterialApp(
    locale: locale,
    theme: AppTheme.build(appTheme),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: page,
  );

  setUp(() {
    appTheme = AppColors.dark;
    currentUserSettings = SettingsModal(darkMode: true, locale: 'id');
  });

  testWidgets(
    'NChat onboarding: Indonesian policy document, back and one-time-code input',
    (tester) async {
      final loc = lookupAppLocalizations(locale);
      String? received;
      final welcome = Builder(
        builder: (context) => NChatWelcome(
          onStart: () {
            Navigator.of(context).push<void>(
              MaterialPageRoute(
                builder: (context) => NChatOnboardingScaffold(
                  step: 3,
                  onBack: () => Navigator.pop(context),
                  child: NChatRegistrationStep(
                    child: NChatVerificationField(
                      resendAt: 0,
                      busy: false,
                      onResend: () => fail('unexpected resend'),
                      onVerify: (code) => received = code,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
      await tester.pumpWidget(app(welcome));
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.aiPrivacy));
      await tester.pumpAndSettle();
      expect(find.byType(NovaPolicyReader), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.text(loc.nchatGetStarted));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '011 010');
      await tester.pump();
      expect(received, '011010');
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'installed signer loads curated ID music and retains a favorite on restart',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'nova-music-test-',
      );
      const key = 'device_music';
      final box = await Hive.openBox(key, path: directory.path);
      final music = MusicController(storage: box);
      var closed = false;
      addTearDown(() async {
        if (!closed) music.dispose();
        if (Hive.isBoxOpen(key)) await Hive.box(key).close();
        await directory.delete(recursive: true);
      });
      expect(music.repository.youtubeConfigured, isTrue);
      final tracks = await music.repository.loadShelfTracks('');
      expect(
        tracks,
        isNotEmpty,
        reason: 'Expected playable Indonesian chart metadata',
      );
      expect(tracks.every((t) => t.isYouTube && !t.madeForKids), isTrue);
      expect(
        tracks.map(MusicTrendingService.songKey).toSet().length,
        tracks.length,
      );
      expect(
        tracks.any(
          (t) => RegExp(
            r'\b(dangdut|koplo|karaoke)\b',
            caseSensitive: false,
          ).hasMatch(t.title),
        ),
        isFalse,
      );
      final dispatched = music.repository.quota.reads;
      expect(dispatched, greaterThan(0));
      await music.repository.loadShelfTracks('');
      expect(music.repository.quota.reads, dispatched);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: app(const Scaffold(body: MusicPage())),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.text(tracks.first.title), findsWidgets);
      expect(music.playing, isFalse);
      expect(music.history, isEmpty);
      music.favorite(tracks.first);
      await tester.pumpWidget(const SizedBox.shrink());
      music.dispose();
      closed = true;
      await box.flush();
      await box.close();
      final reopened = await Hive.openBox(key, path: directory.path);
      final restored = MusicController(storage: reopened);
      addTearDown(restored.dispose);
      expect(restored.favorites.single.id, tracks.first.id);
      expect(restored.playing, isFalse);
      expect(restored.history, isEmpty);
    },
  );
}
