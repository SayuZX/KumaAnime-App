import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:kumaanime/ui/pages/music/trackWidgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../nova_capture.dart';
import 'music_fixtures.dart';

class _LibraryRepository extends FixtureRepository {
  int lookups = 0;

  @override
  Future<LyricsData?> fetchLyrics(
    MusicTrack track, {
    bool forceRefresh = false,
  }) async {
    lookups++;
    return LyricsData(
      trackId: track.id,
      source: 'LRCLIB',
      syncedLines: const [
        LyricsLine(timeMs: 0, text: 'First cue'),
        LyricsLine(timeMs: 1400, text: 'Second cue'),
      ],
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final android = TargetPlatformVariant.only(TargetPlatform.android);
  late MusicController music;
  late FocusBridge bridge;
  late _LibraryRepository repository;
  late AppLocalizations loc;

  Future<void> show(
    WidgetTester tester, {
    Widget body = const MusicPage(),
  }) async {
    final previous = currentUserSettings;
    final theme = appTheme;
    currentUserSettings = SettingsModal.fromMap({});
    appTheme = AppColors.dark;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 812);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final box = await Hive.openBox('native_player', bytes: Uint8List(0));
    bridge = FocusBridge()..supportsBackgroundPlayback = true;
    repository = _LibraryRepository();
    music = MusicController(
      storage: box,
      playback: bridge,
      repository: repository,
    );
    music.preferences.haptics = false;
    addTearDown(() async {
      tester.view.reset();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      music.dispose();
      await box.close();
      currentUserSettings = previous;
      appTheme = theme;
    });
    await tester.runAsync(loadNovaFonts);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: music),
          ChangeNotifierProvider.value(value: AudioFxService.instance),
        ],
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(AppColors.dark, fontFamily: 'NotoSans'),
          locale: const Locale('en'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: child!,
          ),
          home: Scaffold(
            body: body,
            bottomNavigationBar: const MusicMiniPlayer(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    loc = AppLocalizations.of(tester.element(find.byType(MusicMiniPlayer)));
  }

  void playing(int position) => bridge.updates.add({
    'request': music.playbackRequest,
    'musicState': 'playing',
    'position': position,
    'duration': 90000,
    'seekable': true,
  });

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Library rejects a signed link, adds without autoplay and keeps playlist copies private',
    (tester) async {
      await show(tester);
      expect(find.text(loc.musicNoProviderKey), findsOneWidget);
      await tap(tester, find.text(loc.musicAudioLibrary));
      expect(find.text(loc.musicPickAudio), findsOneWidget);
      expect(find.text(loc.musicAudioEmpty), findsOneWidget);
      await tap(tester, find.text(loc.musicAddStream));
      await tap(tester, find.text(loc.stgCancel));
      expect(music.audioLibrary, isEmpty);
      await tap(tester, find.text(loc.musicAddStream));
      final fields = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(TextField),
      );
      const address = 'https://library.example/night.flac';
      await tester.enterText(fields.first, '$address?access=temporary');
      await tester.enterText(fields.last, 'Night shift');
      await tap(tester, find.text(loc.accountSave));
      expect(find.text(loc.musicStreamInvalid), findsOneWidget);
      expect(music.audioLibrary, isEmpty);
      await tester.enterText(fields.first, address);
      await tap(tester, find.text(loc.accountSave));
      expect(music.current, isNull);
      expect(music.audioLibrary.single.title, 'Night shift');
      expect(find.text('Night shift'), findsOneWidget);
      await captureNova(tester, 'music-audio-library');
      await tester.enterText(find.byType(TextField), 'Missing recording');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text(loc.musicAudioNoMatches), findsOneWidget);
      expect(find.text(loc.musicNoProviderKey), findsNothing);
      await tester.enterText(find.byType(TextField), 'Night');
      await tester.pumpAndSettle();
      music.createPlaylist('Commute');
      await tap(tester, find.byTooltip(loc.musicTrackMenu));
      expect(find.text(loc.musicWatchYouTube), findsNothing);
      expect(find.text(loc.musicArtistPage), findsNothing);
      expect(find.byIcon(Icons.share_rounded), findsNothing);
      expect(find.textContaining('library.example'), findsNothing);
      await tap(
        tester,
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(loc.musicPlaylists),
        ),
      );
      await tap(tester, find.text('Commute'));
      await tap(tester, find.text(loc.sheetDone));
      expect(music.playlists['Commute']!.single.audioUri, Uri.parse(address));
      await tap(tester, find.byTooltip(loc.musicTrackMenu));
      await tap(tester, find.text(loc.musicForgetAudio));
      await tap(tester, find.text(loc.musicForgetAudio).last);
      expect(music.audioLibrary, isEmpty);
      expect(music.playlists['Commute']!.single.playable, isTrue);
      expect(music.current, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Device picker cancellation is silent, picker errors are recoverable and files play from playlists',
    (tester) async {
      await show(tester);
      const channel = MethodChannel('app.kumaanime/music');
      final messenger = tester.binding.defaultBinaryMessenger;
      var attempts = 0;
      const uri =
          'content://com.android.providers.media.documents/document/audio%3A42';
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method != 'pickAudio') return null;
        switch (++attempts) {
          case 1:
            return <Map>[];
          case 2:
            throw PlatformException(
              code: 'permission',
              message: 'private file path',
            );
          default:
            return [
              {
                'uri': uri,
                'title': 'First light',
                'artist': 'Northbound',
                'seconds': 90,
              },
            ];
        }
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      await tap(tester, find.text(loc.musicAudioLibrary));
      await tap(tester, find.text(loc.musicPickAudio));
      expect(find.text(loc.musicPickFailed), findsNothing);
      expect(music.audioLibrary, isEmpty);
      await tap(tester, find.text(loc.musicPickAudio));
      expect(find.text(loc.musicPickFailed), findsOneWidget);
      expect(find.textContaining('private file path'), findsNothing);
      await tap(tester, find.text(loc.musicPickAudio));
      expect(find.text(loc.musicPickFailed), findsNothing);
      expect(music.audioLibrary.single.audioUri, Uri.parse(uri));
      expect(music.current, isNull);
      music.createPlaylist('Morning');
      await tester.pumpAndSettle();
      await tap(tester, find.text(loc.musicPlaylists));
      await tap(tester, find.text('Morning'));
      expect(find.byType(MusicCollectionPage), findsOneWidget);
      await tap(tester, find.text(loc.musicAddTracks));
      await tap(tester, find.text('First light'));
      await tap(tester, find.text(loc.sheetDone));
      expect(music.playlists['Morning']!.single.audioUri, Uri.parse(uri));
      await tap(tester, find.text(loc.musicPlayAll));
      playing(2000);
      await tester.pumpAndSettle();
      expect(music.playing, isTrue);
      expect(music.current?.audioUri, Uri.parse(uri));
      expect(bridge.commands.map((e) => e.$1), isNot(contains('openMusic')));
      await music.stop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'Device artwork, opt-in lyrics, queue and EQ follow the native session across collapse',
    (tester) async {
      await show(tester, body: const SizedBox.shrink());
      final uri = Uri.parse(
        'content://com.android.providers.media.documents/document/audio%3A42',
      );
      final id = MusicTrack.audio(uri: uri, title: 'Window seat').id;
      final art = Uri.file(
        '/data/user/0/nova/cache/nova_music_art/${id.substring(6)}.jpg',
      );
      final song = MusicTrack.audio(
        uri: uri,
        title: 'Window seat',
        artist: 'Northbound',
        art: art.toString(),
        seconds: 90,
      );
      final keys = <Object>[];
      await tester.runAsync(() async {
        final image = await decodeImageFromList(
          await File('assets/decorations/banners/neon.webp').readAsBytes(),
        );
        for (final width in [16, for (int w = 32; w <= 416; w += 32) w]) {
          final key = await ResizeImage(
            FileImage(File.fromUri(art)),
            width: width,
            height: width == 16 ? 16 : null,
          ).obtainKey(ImageConfiguration.empty);
          imageCache.putIfAbsent(
            key,
            () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image.clone())),
            ),
          );
          keys.add(key);
        }
        image.dispose();
        final palette = await ArtworkPaletteService.instance.extract(song.art);
        expect(palette, isNotNull);
        expect(palette!.primary.a, 1);
      });
      addTearDown(() {
        for (final key in keys) {
          imageCache.evict(key);
        }
      });
      final stream = await music.addAudioStream(
        'https://library.example/sound.flac',
        'Night shift',
      );
      await music.playCollection([song, stream]);
      await tester.pump();
      playing(2000);
      await tester.pumpAndSettle();
      expect(music.playing, isTrue);
      expect(music.current?.id, song.id);
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      expect(find.text('Nova Music · ${loc.musicDeviceAudio}'), findsOneWidget);
      expect(find.byType(MusicArtDesign), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(TrackCover),
          matching: find.byType(Image),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('YouTube'), findsNothing);
      expect(find.byTooltip('Spatial Audio'), findsOneWidget);
      expect(find.byTooltip(loc.musicSleepTimer), findsOneWidget);
      await captureNova(tester, 'music-native-cover');
      await tap(tester, find.byTooltip(loc.audioFxEqualizer));
      expect(find.text(loc.audioFxEnable), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip(loc.musicFavorite));
      expect(music.liked(song), isTrue);
      await tap(tester, find.byTooltip(loc.musicLyrics));
      expect(repository.lookups, 0);
      await tap(tester, find.text(loc.musicFindLyrics));
      expect(repository.lookups, 1);
      expect(find.text('Second cue'), findsOneWidget);
      await tap(tester, find.text('Second cue'));
      expect(music.position.value, 1400);
      expect(bridge.commands.last.$1, 'seekMusic');
      await tap(tester, find.byTooltip('${loc.musicUpNext} (2)'));
      expect(find.text(loc.imRelated), findsNothing);
      expect(find.text('Night shift'), findsOneWidget);
      await tap(tester, find.byTooltip(loc.musicMoveSong).last);
      await tap(tester, find.text(loc.musicMoveUp));
      expect(music.queue.first.id, stream.id);
      expect(music.current?.id, song.id);
      await tap(tester, find.byTooltip('Close'));
      expect(find.byType(MusicFullPlayer), findsNothing);
      expect(music.playing, isTrue);
      playing(3500);
      await tester.pump();
      await tap(tester, find.text(song.title));
      expect(music.position.value, 3500);
      expect(
        bridge.commands.where((e) => e.$1 == 'connectAudio'),
        hasLength(1),
      );
      await music.stop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'A revoked file grant offers local recovery without a YouTube handoff',
    (tester) async {
      await show(tester, body: const SizedBox.shrink());
      final track = MusicTrack.audio(
        uri: Uri.parse('content://media/external/audio/media/21'),
        title: 'Evening train',
      );
      await music.start([track], 0);
      await tester.pump();
      bridge.updates.add({
        'request': music.playbackRequest,
        'musicState': 'unavailable',
        'error': 'permission',
      });
      await tester.pumpAndSettle();
      expect(find.text(loc.musicAudioPermission), findsOneWidget);
      expect(find.text(loc.musicOpenYouTubeMusic), findsNothing);
      expect(find.textContaining('content://'), findsNothing);
      expect(music.history, isEmpty);
      await tap(tester, find.byTooltip(loc.retry));
      playing(2000);
      await tester.pumpAndSettle();
      expect(music.playing, isTrue);
      expect(find.text(loc.musicAudioPermission), findsNothing);
      expect(find.byTooltip(loc.dlPause), findsOneWidget);
      expect(bridge.commands.map((e) => e.$1), isNot(contains('openMusic')));
      await music.stop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );

  testWidgets(
    'backgrounding before presentation consumes the route request without stopping audio',
    (tester) async {
      await show(tester, body: const SizedBox.shrink());
      final stream = await music.addAudioStream(
        'https://library.example/sound.flac',
        'Night shift',
      );
      await music.start([stream], 0);
      expect(music.needsPlayerPresentation, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      playing(4500);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(music.needsPlayerPresentation, isFalse);
      expect(find.byType(MusicFullPlayer), findsNothing);
      expect(music.playing, isTrue);
      expect(music.position.value, 4500);
      expect(bridge.commands.map((e) => e.$1), isNot(contains('closeMusic')));
      await music.stop();
      await tester.pumpWidget(const SizedBox.shrink());
    },
    variant: android,
  );
}
