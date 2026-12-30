import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';
import 'package:kumaanime/features/music/widgets/playlist_tools.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'music_fixtures.dart';

class _Unavailable extends FixtureRepository {
  @override
  Future<List<MusicTrack>> loadShelfTracks(
    String query, {
    bool refresh = false,
  }) async {
    throw const YouTubeApiException(YouTubeApiErrorKind.quotaExceeded);
  }
}

void main() {
  testWidgets(
    'quota failure preserves local playlists, genre controls and search at large text sizes',
    (tester) async {
      currentUserSettings = SettingsModal.fromMap({});
      appTheme = AppColors.dark;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final box = await Hive.openBox('discovery_home', bytes: Uint8List(0));
      final music = MusicController(
        playback: FocusBridge(),
        storage: box,
        repository: _Unavailable(),
      );
      addTearDown(() async {
        music.dispose();
        await box.close();
      });
      music.createPlaylist('Offline favorites');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.4),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: const Scaffold(body: MusicPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final loc = AppLocalizations.of(tester.element(find.byType(MusicPage)));
      expect(find.text(loc.musicApiQuota), findsOneWidget);
      expect(find.text(loc.musicLocalLibrary), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.byTooltip(loc.discoveryPreferences));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(loc.discoveryIndonesianPop).first);
      await tester.tap(find.text(loc.discoveryIndonesianPop).first);
      await tester.pumpAndSettle();
      expect(music.taste.isFavorite(MusicGenre.indonesianPop), isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text(loc.musicPlaylists).first);
      await tester.tap(find.text(loc.musicPlaylists).first);
      await tester.pumpAndSettle();
      expect(find.byType(MusicPlaylistTools), findsOneWidget);
      await tester.ensureVisible(find.text('Offline favorites'));
      expect(find.text('Offline favorites'), findsOneWidget);
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
