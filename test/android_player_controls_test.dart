import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/watch/androidPlayerControls.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/player/squigglySlider.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _Video extends Fake implements VideoController {
  @override
  final duration = 60000;
  @override
  int position = 5000;
  @override
  final buffered = 25;
  @override
  bool isPlaying = false;
  Duration? target;

  @override
  Future<void> seekTo(Duration duration) async => target = duration;
}

void main() {
  testWidgets(
    'Android controls stay anchored and scrub without forcing playback',
    (tester) async {
      currentUserSettings = SettingsModal(darkMode: true, cardScale: 1.0);
      appTheme = AppColors.dark;
      final video = _Video();
      final player = PlayerProvider(video, false);
      final stream = VideoStream(
        url: 'https://example.test/video.mp4',
        quality: '720p',
        server: 'test',
        backup: false,
      );
      final data = PlayerDataProvider(
        initialStreams: [stream],
        initialStream: stream,
        epLinks: [],
        showTitle: 'Movie',
        selectedSource: 'test',
        showId: 1,
        startIndex: 0,
        altDatabases: [],
        lastWatchDuration: null,
      );
      final subtitles = SubtitleController();
      addTearDown(() {
        subtitles.dispose();
        player.dispose();
        data.dispose();
      });
      var claimed = false;
      player.bindPlayback(
        offline: false,
        play: () async {
          claimed = true;
        },
        changeEpisode: (_) async {},
        changeServer: (_) async {},
        retry: () async {},
        onQualitySettled: () {},
      );
      for (final size in const [
        Size(320, 180),
        Size(375, 211),
        Size(800, 450),
      ]) {
        final padding = size.width < 400
            ? EdgeInsets.zero
            : const EdgeInsets.fromLTRB(30, 14, 8, 22);
        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: MultiProvider(
                providers: [
                  ChangeNotifierProvider.value(value: player),
                  ChangeNotifierProvider.value(value: data),
                  ChangeNotifierProvider.value(value: subtitles),
                ],
                child: MediaQuery(
                  data: MediaQueryData(
                    size: size,
                    padding: padding,
                    textScaler: const TextScaler.linear(2),
                    disableAnimations: true,
                  ),
                  child: SizedBox.fromSize(
                    size: size,
                    child: const AndroidPlayerControls(),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(
          tester.getCenter(find.byType(NovaPlayPauseGlyph)),
          size.center(Offset.zero),
        );
        final fullscreen = tester.getRect(find.byTooltip('Full screen'));
        expect(
          size.width - fullscreen.right,
          inInclusiveRange(padding.right, padding.right + 20),
        );
        expect(
          size.height - fullscreen.bottom,
          inInclusiveRange(padding.bottom, padding.bottom + 12),
        );
        final minimize = tester.getRect(find.byTooltip('Go Back'));
        expect(
          minimize.left,
          inInclusiveRange(padding.left, padding.left + 20),
        );
        expect(minimize.top, inInclusiveRange(padding.top, padding.top + 12));
        await tester.tap(find.byTooltip('Full screen'));
        await tester.pump();
        expect(player.fullscreen, isTrue);
        await tester.tapAt(minimize.center);
        await tester.pump();
        expect(player.fullscreen, isFalse);
      }
      await tester.tap(find.byType(StyledSeekBar));
      await tester.pump();
      expect(video.target, const Duration(seconds: 30));
      expect(claimed, isFalse);
      await tester.tap(find.byType(NovaPlayPauseGlyph));
      await tester.pump();
      expect(claimed, isTrue);
      video.isPlaying = true;
      player.updatePlayState(PlayerState.buffering);
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byTooltip('Pause'), findsOneWidget);
    },
  );

  testWidgets(
    'timeline ticks reveal the next episode and respect cancellation',
    (tester) async {
      final settings = currentUserSettings;
      currentUserSettings = SettingsModal(
        autoPlayNext: true,
        autoPlayCountdown: 10,
      );
      addTearDown(() => currentUserSettings = settings);
      final video = _Video();
      final player = PlayerProvider(video, false);
      final stream = VideoStream(
        url: 'source',
        quality: '720p',
        server: 'test',
        backup: false,
      );
      final data = PlayerDataProvider(
        initialStreams: [stream],
        initialStream: stream,
        epLinks: [
          EpisodeDetails(episodeLink: 'first', episodeNumber: 1),
          EpisodeDetails(
            episodeLink: 'second',
            episodeNumber: 2,
            episodeTitle: 'Second',
          ),
        ],
        showTitle: 'Show',
        selectedSource: 'test',
        showId: 1,
        startIndex: 0,
        altDatabases: [],
        lastWatchDuration: null,
      );
      final subtitles = SubtitleController();
      addTearDown(() {
        subtitles.dispose();
        player.dispose();
        data.dispose();
      });
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: player),
                ChangeNotifierProvider.value(value: data),
                ChangeNotifierProvider.value(value: subtitles),
              ],
              child: const AndroidPlayerControls(),
            ),
          ),
        ),
      );
      final loc = AppLocalizations.of(
        tester.element(find.byType(AndroidPlayerControls)),
      );
      expect(find.textContaining('Second'), findsNothing);
      video.position = 50001;
      data.updateSliderValue(50);
      await tester.pump();
      expect(find.text('${loc.pcNextIn(10)} · Second'), findsOneWidget);
      video.position = 51000;
      data.updateSliderValue(51);
      await tester.pump();
      expect(find.text('${loc.pcNextIn(9)} · Second'), findsOneWidget);
      await tester.tap(find.byTooltip(loc.pcCancel));
      await tester.pump();
      expect(find.textContaining('Second'), findsNothing);
      video.position = 52000;
      data.updateSliderValue(52);
      await tester.pump();
      expect(find.textContaining('Second'), findsNothing);
    },
  );
}
