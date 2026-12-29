import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/content/content.dart'
    show ContentItem, ContentUnit, ContentFailure, ContentSource;
import 'package:kumaanime/features/content/playback/playback.dart';
import 'package:kumaanime/features/content/playback/engine.dart';
import 'package:kumaanime/features/content/playback/session.dart';
import 'package:kumaanime/features/content/playback/viewport.dart';
import 'package:kumaanime/features/player/player.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/watch/androidPlayerControls.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitleText.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:provider/provider.dart';

class _Engine extends Fake implements CatalogEngine {
  @override
  final viewport = CatalogViewport();
  @override
  final tracks = ValueNotifier(const kit.Tracks());
  @override
  final snapshot = ValueNotifier(
    const NovaPlaybackSnapshot(
      status: NovaPlaybackStatus.paused,
      position: Duration(minutes: 5, seconds: 12),
      duration: Duration(hours: 1, minutes: 24),
      buffered: Duration(minutes: 10),
      isInitialized: true,
      speed: 1.5,
    ),
  );
  @override
  Stream<ContentFailure> get errors => failures.stream;
  final failures = StreamController<ContentFailure>.broadcast();
  final prepared = <String>[];
  @override
  int? get preferredHeight => null;
  @override
  Future<void> prepare(ContentSource source, NovaMediaSource media) async {
    prepared.add(source.url);
    throw const ContentFailure('region');
  }

  @override
  Future<void> unload() async {
    snapshot.value = const NovaPlaybackSnapshot();
  }

  @override
  Widget buildVideoSurface(BuildContext context) =>
      const ColoredBox(color: Colors.black);
  @override
  Stream<List<String>> get embedded => const Stream.empty();
  @override
  bool get supportsPip => true;
  @override
  bool get ready => true;
  @override
  bool get allowBackground => false;
  @override
  Future<void> seekTo(Duration position) async {
    snapshot.value = snapshot.value.copyWith(position: position);
  }

  @override
  Future<void> setPip(bool enabled) async {
    snapshot.value = snapshot.value.copyWith(isPip: enabled);
  }

  @override
  Future<void> dispose() async {
    unawaited(failures.close());
    tracks.dispose();
    snapshot.dispose();
  }
}

class _Video extends Fake implements VideoController {
  @override
  final duration = 5040000;
  @override
  final position = 312000;
  @override
  final buffered = 600;
  @override
  final isPlaying = false;
}

const _title = 'Di balik cahaya: perjalanan menuju cakrawala';
const _line = 'Langit masih cerah.';
const _phase = String.fromEnvironment('NOVA_PLAYER_RENDER');

Future<void> _capture(
  WidgetTester tester,
  GlobalKey boundary,
  String name,
) async {
  if (_phase.isEmpty) return;
  await tester.runAsync(() async {
    final image =
        await (boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary)
            .toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      final out = File('output/nova-rework/$_phase/playback-$name.png');
      await out.parent.create(recursive: true);
      await out.writeAsBytes(data!.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  testWidgets(
    'a regional rejection stops recovery before another source and excludes unrelated providers',
    (tester) async {
      final engine = _Engine();
      final unit = ContentUnit.fromMap({
        'id': 'test:1',
        'number': 1,
        'sources': [
          for (final name in ['a', 'b', 'foreign'])
            {
              'url': 'https://example.org/$name.mp4',
              'format': 'mp4',
              'license': 'Public domain',
              'provider': name == 'foreign' ? 'unrelated' : 'test',
            },
        ],
      });
      final session = CatalogSession(
        item: ContentItem.fromMap({
          'id': 'test:film',
          'kind': 'anime',
          'provider': 'test',
          'title': _title,
        }),
        initial: unit,
        episodes: [unit],
        strings: await AppLocalizations.delegate.load(const Locale('id')),
        playbackEngine: engine,
      );
      addTearDown(session.dispose);
      await session.open(unit, selected: unit.sources.first);
      expect(engine.prepared, [unit.sources.first.url]);
      expect(session.failure, 'region');
      expect(session.canRetry, isFalse);
      expect(session.choices.map((s) => s.provider), ['test', 'test']);
      expect(session.loading, isFalse);
    },
  );

  const cases = [
    ('inline', Size(360, 203), EdgeInsets.zero, 1.0),
    ('portrait', Size(412, 915), EdgeInsets.fromLTRB(0, 44, 0, 28), 1.3),
    ('landscape', Size(800, 360), EdgeInsets.fromLTRB(42, 0, 8, 18), 2.0),
  ];
  for (final android in [false, true]) {
    final route = android ? 'android' : 'catalog';
    testWidgets(
      '$route preserves controls across viewport changes and countdown',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final settings = currentUserSettings;
        currentUserSettings = SettingsModal(
          darkMode: true,
          reduceMotion: true,
          autoPlayNext: true,
        );
        addTearDown(() => currentUserSettings = settings);
        appTheme = AppColors.dark;
        await tester.runAsync(() async {
          for (final font in ['NotoSans', 'Inter', 'Rubik']) {
            final weight = font == 'Rubik' ? 'Medium' : 'Regular';
            await (FontLoader(font)
                  ..addFont(
                    rootBundle.load('lib/assets/fonts/$font-$weight.ttf'),
                  )
                  ..addFont(rootBundle.load('lib/assets/fonts/$font-Bold.ttf')))
                .load();
          }
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => false,
        );
        final boundary = GlobalKey();
        final strings = await AppLocalizations.delegate.load(
          const Locale('id'),
        );
        late Widget controls;
        late CatalogSession session;
        late PlayerProvider player;
        if (android) {
          player = PlayerProvider(_Video(), false);
          final stream = VideoStream(
            url: 'https://example.test/video.mp4',
            quality: '720p',
            server: 'test',
            backup: false,
          );
          final data = PlayerDataProvider(
            initialStreams: [stream],
            initialStream: stream,
            epLinks: [
              EpisodeDetails(
                episodeLink: '1',
                episodeNumber: 1,
                episodeTitle: 'Perjalanan dimulai',
              ),
              EpisodeDetails(
                episodeLink: '2',
                episodeNumber: 2,
                episodeTitle: 'Di ujung langit',
              ),
            ],
            showTitle: _title,
            selectedSource: 'test',
            showId: 1,
            startIndex: 0,
            altDatabases: [],
            lastWatchDuration: null,
          );
          data.updateTimeStamps('05:12', '1:24:00');
          data.updateSliderValue(312);
          final subtitles = SubtitleController();
          addTearDown(() {
            subtitles.dispose();
            player.dispose();
            data.dispose();
          });
          controls = MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: player),
              ChangeNotifierProvider.value(value: data),
              ChangeNotifierProvider.value(value: subtitles),
            ],
            child: const AndroidPlayerControls(),
          );
        } else {
          final episodes = [
            for (final number in [1, 2])
              ContentUnit.fromMap({'id': 'test:$number', 'number': number}),
          ];
          session = CatalogSession(
            item: ContentItem.fromMap({
              'id': 'test:film',
              'provider': 'test',
              'kind': 'anime',
              'title': _title,
            }),
            initial: episodes.first,
            episodes: episodes,
            strings: strings,
            playbackEngine: _Engine(),
          )..loading = false;
          addTearDown(session.dispose);
          session.controls.updateCatalog(
            source: const NovaMediaSource(
              url: 'https://example.test/video.mp4',
              qualityLabel: '720p',
              serverLabel: 'Nova',
              totalEpisodes: 2,
            ),
            episodes: [
              for (final (i, unit) in episodes.indexed)
                NovaEpisodeItem(
                  index: i,
                  number: unit.number,
                  title: unit.title,
                ),
            ],
          );
          session.captions.current.value = [
            Subtitle(
              dialogue: _line,
              start: Duration.zero,
              end: const Duration(minutes: 6),
            ),
          ];
          controls = CatalogPlaybackView(session);
        }
        for (final (name, size, inset, scale) in cases) {
          tester.view.physicalSize = size;
          await tester.pumpWidget(
            RepaintBoundary(
              key: boundary,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: AppTheme.build(appTheme),
                locale: const Locale('id'),
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  ...GlobalMaterialLocalizations.delegates,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  backgroundColor: Colors.black,
                  body: MediaQuery(
                    data: MediaQueryData(
                      size: size,
                      padding: inset,
                      viewPadding: inset,
                      textScaler: TextScaler.linear(scale),
                      disableAnimations: true,
                    ),
                    child: controls,
                  ),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 500));
          final resize = find.byTooltip(strings.nvpScreen);
          final back = find.byTooltip(strings.imGoBack);
          expect(tester.takeException(), isNull);
          final center = android
              ? find.byType(NovaPlayPauseGlyph)
              : find.byIcon(Icons.play_arrow_rounded);
          await _capture(tester, boundary, '$route-$name');
          final top = tester.getRect(back), bottom = tester.getRect(resize);
          expect(top.left, inInclusiveRange(inset.left, inset.left + 16));
          expect(top.top, inInclusiveRange(inset.top, inset.top + 8));
          expect(
            size.width - bottom.right,
            inInclusiveRange(inset.right, inset.right + 16),
          );
          expect(
            size.height - bottom.bottom,
            inInclusiveRange(inset.bottom, inset.bottom + 8),
          );
          expect(tester.getCenter(center), size.center(Offset.zero));
          if (_phase.isNotEmpty)
            debugPrint(
              '$route/$name: $top, ${tester.getCenter(center)}, $bottom',
            );
          expect(bottom.size, const Size.square(48));
          expect(top.size, const Size.square(48));
          if (!android) {
            final subtitle = tester.getRect(find.byType(SubtitleText));
            final progress = tester.getRect(find.byType(NovaProgressBar));
            if (_phase.isNotEmpty)
              debugPrint('$route/$name: caption=$subtitle progress=$progress');
            expect(subtitle.bottom, lessThanOrEqualTo(progress.top));
            expect(
              subtitle.top,
              greaterThanOrEqualTo(
                tester.getRect(find.byTooltip(strings.ncmPlay)).bottom,
              ),
            );
          }
          await tester.tap(resize);
          await tester.pump();
          expect(
            android ? player.fullscreen : session.controls.fullscreen.value,
            isTrue,
          );
          expect(tester.getRect(find.byTooltip(strings.nvpMinimize)), top);
          expect(tester.getRect(find.byTooltip(strings.nvpExitScreen)), bottom);
          await tester.tap(find.byTooltip(strings.nvpMinimize));
          await tester.pump();
          expect(
            android ? player.fullscreen : session.controls.fullscreen.value,
            isFalse,
          );
          if (!android && name == 'landscape') {
            session.controls.startNextEpisodeCountdown();
            await tester.pump();
            await _capture(tester, boundary, '$route-$name-next');
            final cancel = tester.getRect(find.byTooltip(strings.pcCancel));
            if (_phase.isNotEmpty) debugPrint('cancel: $cancel');
            expect(cancel.overlaps(bottom), isFalse);
            await tester.tap(resize);
            await tester.pump();
            expect(session.controls.fullscreen.value, isTrue);
            await tester.binding.handlePopRoute();
            await tester.pump();
            expect(session.controls.fullscreen.value, isFalse);
            await tester.tap(find.byTooltip(strings.pcCancel));
            await tester.pump();
            expect(session.controls.nextEpisode.value.visible, isFalse);
            await tester.tap(find.byTooltip(strings.pcPip));
            await tester.pump();
            expect(session.controls.snapshot.isPip, isTrue);
            expect(resize, findsNothing);
            expect(find.byType(SubtitleText), findsOneWidget);
            await tester.tap(find.byTooltip(strings.nvpExitScreen));
            await tester.pump();
            expect(session.controls.snapshot.isPip, isFalse);
            expect(session.controls.snapshot.speed, 1.5);
            expect(
              session.controls.snapshot.position,
              const Duration(minutes: 5, seconds: 12),
            );
          }
        }
      },
    );
  }
}
