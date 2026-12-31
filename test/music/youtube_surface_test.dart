import 'dart:async';
import 'dart:io';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/features/music/settings/music_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../nova_capture.dart';
import 'music_fixtures.dart';

class _Remote extends FocusBridge {
  bool denied = false;
  bool playDenied = false;
  final pending = Completer<MusicTransport?>();
  bool pendingFirst = false;

  List<String> get opened => [
    for (final (method, args) in commands)
      if (method == 'openMusic') (args as Map)['videoId'] as String,
  ];

  @override
  Future<void> send(String command, [Object? argument]) async {
    await super.send(command, argument);
    if (playDenied && command == 'playMusic') {
      throw PlatformException(code: 'music_unavailable');
    }
  }

  @override
  Future<MusicTransport?> connect(int request, String videoId) async {
    if (pendingFirst) {
      pendingFirst = false;
      return pending.future;
    }
    if (denied) throw PlatformException(code: 'music_unavailable');
    final remote = YouTubeMusicTransport(this, request);
    await remote.connect(videoId);
    return remote;
  }

  void state(int request, String action, int position, {bool seekable = true}) {
    updates.add({
      'request': request,
      'musicState': action,
      'position': position,
      'duration': 192000,
      'seekable': seekable,
    });
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'YouTube playback stays inside Nova without opening a visible player',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      const channel = MethodChannel('plugins.flutter.io/url_launcher');
      final opened = <Map>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
        call,
      ) async {
        opened.add(call.arguments as Map);
        return true;
      });
      final box = await Hive.openBox('external_yt', bytes: Uint8List(0));
      final music = MusicController(
        storage: box,
        repository: FixtureRepository(),
      );
      addTearDown(() async {
        music.dispose();
        await box.close();
      });
      final tracks = [
        testVideo('AA-0_1234Bb', title: 'Same'),
        testVideo('zz_1111-222', title: 'Same'),
      ];
      await music.start(tracks, 1);
      await tester.pump();
      expect(music.current, same(tracks.last));
      expect(opened, isEmpty);
      expect(music.history, isEmpty);
      await music.previous();
      await tester.pump();
      expect(opened, isEmpty);
      expect(music.playing, isFalse);
    },
  );

  test('leaving before a denied connection resolves cancels the pending YouTube launch', () async {
    final box = await Hive.openBox('canceled_yt', bytes: Uint8List(0));
    final bridge = _Remote()..pendingFirst = true;
    final music = MusicController(
      storage: box,
      playback: bridge,
      repository: FixtureRepository(),
    );
    addTearDown(() async {
      music.dispose();
      await box.close();
    });
    await music.start(soundtracks(), 0);
    await music.stop();
    bridge.pending.completeError(PlatformException(code: 'music_unavailable'));
    await pumpEventQueue();
    expect(bridge.opened, isEmpty);
    expect(music.current, isNull);
    expect(music.history, isEmpty);
  });

  test('a denied or stale provider never gets credit for a listen or starts the next song', () async {
    final box = await Hive.openBox('provider_test', bytes: Uint8List(0));
    final bridge = _Remote()..denied = true;
    final music = MusicController(
      storage: box,
      playback: bridge,
      repository: FixtureRepository(),
    );
    addTearDown(() async {
      music.dispose();
      await box.close();
    });
    final tracks = soundtracks();
    await music.start(tracks, 0);
    await pumpEventQueue();
    final stale = music.playbackRequest;
    expect(music.failed, isTrue);
    expect(bridge.opened, isEmpty);
    expect(music.history, isEmpty);
    expect(music.canSeek, isFalse);
    expect(bridge.commands.map((c) => c.$1), isNot(contains('playMusic')));
    bridge.denied = false;
    await music.toggle();
    await pumpEventQueue();
    final active = music.playbackRequest;
    expect(active, isNot(stale));
    expect(
      (bridge.commands.firstWhere((c) => c.$1 == 'connectMusic').$2
          as Map)['videoId'],
      tracks.first.id,
    );
    expect(bridge.commands.last.$1, 'playMusic');
    bridge.state(stale, 'playing', 41000);
    bridge.state(active, 'buffering', -1);
    expect(music.history, isEmpty);
    bridge.state(active, 'playing', 0, seekable: false);
    expect(music.canSeek, isFalse);
    await music.seek(42000);
    expect(music.position.value, 0);
    bridge.state(active, 'playing', 1200);
    await music.seek(42000);
    expect((bridge.commands.last.$2 as Map)['milliseconds'], 42000);
    bridge.state(active, 'playing', 42500);
    await music.pause();
    bridge.state(active, 'paused', 42500);
    await music.toggle();
    bridge.state(active, 'playing', 42700);
    expect(music.playing, isTrue);
    expect(music.playCounts[tracks.first.id], 1);
    bridge.state(stale, 'ended', 192000);
    expect(music.index, 0);
    bridge.state(active, 'ended', 192000);
    await pumpEventQueue();
    expect(music.index, 1);
    expect(music.needsPlayerPresentation, isFalse);
    bridge.state(active, 'unavailable', -1);
    expect(music.loading, isTrue);
    bridge.state(music.playbackRequest, 'unavailable', -1);
    expect(music.failed, isTrue);
    expect(music.history, [tracks.first]);
    expect(
      bridge.opened,
      isEmpty,
      reason: 'Playback failure must stay in Nova',
    );
  });

  test('a YouTube ID wins over an old audio association and late requests cannot open the wrong song', () async {
    final box = await Hive.openBox('selected_yt', bytes: Uint8List(0));
    final tracks = soundtracks();
    final bridge = _Remote()
      ..pendingFirst = true
      ..denied = true;
    await box.put(
      'music.audio.youtube.${tracks.last.id}',
      '${tracks.last.id}-12345.mp3',
    );
    final music = MusicController(
      storage: box,
      playback: bridge,
      repository: FixtureRepository(),
    );
    addTearDown(() async {
      music.dispose();
      await box.close();
    });
    await music.start(tracks, 0);
    await music.next();
    await pumpEventQueue();
    bridge.pending.completeError(PlatformException(code: 'music_unavailable'));
    await pumpEventQueue();
    expect(bridge.opened, isEmpty);
    expect(music.current, tracks.last);
    await music.previous();
    await pumpEventQueue();
    expect(bridge.opened, isEmpty);
    await music.skipTo(1);
    await pumpEventQueue();
    expect(bridge.opened, isEmpty);
    expect(music.history, isEmpty);
    expect(music.playCounts, isEmpty);
    expect(music.position.value, 0);
    expect(music.playing, isFalse);
  });

  test(
    'play denial stays in Nova and confirmed playback never opens a link',
    () async {
      final box = await Hive.openBox('unavailable_yt', bytes: Uint8List(0));
      final bridge = _Remote()..playDenied = true;
      final music = MusicController(
        storage: box,
        playback: bridge,
        repository: FixtureRepository(),
      );
      addTearDown(() async {
        music.dispose();
        await box.close();
      });
      final tracks = soundtracks();
      await music.playCollection(tracks);
      await pumpEventQueue();
      expect(music.failed, isTrue);
      expect(bridge.opened, isEmpty);
      expect(music.history, isEmpty);
      bridge..playDenied = false;
      await music.toggle();
      await pumpEventQueue();
      bridge.state(music.playbackRequest, 'playing', 1000);
      expect(music.playing, isTrue);
      bridge.state(music.playbackRequest, 'unavailable', -1);
      await pumpEventQueue();
      expect(bridge.opened, isEmpty);
      expect(music.playing, isFalse);
      expect(music.history, [tracks.first]);
      await music.stop();
      bridge.denied = true;
      await music.appendAll(tracks);
      await pumpEventQueue();
      expect(bridge.opened, isEmpty);
      await music.startRadio(tracks.last);
      await pumpEventQueue();
      expect(bridge.opened, isEmpty);
    },
  );

  testWidgets(
    'cover stays in the foreground; lyrics, queue, menus and collapse share one transport',
    (tester) async {
      final previous = currentUserSettings;
      final theme = appTheme;
      currentUserSettings = SettingsModal.fromMap({});
      appTheme = AppColors.dark;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final box = await Hive.openBox('music_cover', bytes: Uint8List(0));
      final bridge = FocusBridge();
      final music = MusicController(
        storage: box,
        playback: bridge,
        repository: FixtureRepository(
          cues: const [
            LyricsLine(timeMs: 0, text: 'Satu gerbong, dua jendela'),
            LyricsLine(timeMs: 24500, text: 'Kota menyala di ujung rel'),
            LyricsLine(timeMs: 49000, text: 'Pintu berikutnya terbuka'),
          ],
        ),
      );
      music.preferences
        ..animatedBackground = false
        ..haptics = false;
      final song = MusicTrack.youtube(
        videoId: 'music000001',
        title: 'Senja di Stasiun',
        artist: 'Studio Utara',
        seconds: 210,
        art: 'https://art.invalid/rail.webp',
      )!;
      final cacheKeys = <Object>[];
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        for (final key in cacheKeys) {
          imageCache.evict(key);
        }
        currentUserSettings = previous;
        appTheme = theme;
        music.dispose();
        await box.close();
      });
      await tester.runAsync(() async {
        await loadNovaFonts();
        final image = await decodeImageFromList(
          await File('assets/decorations/banners/neon.webp').readAsBytes(),
        );
        for (final width in [16, for (var w = 32; w <= 480; w += 32) w]) {
          final key = await ResizeImage(
            CachedNetworkImageProvider(song.art),
            width: width,
            height: width == 16 ? 16 : null,
          ).obtainKey(ImageConfiguration.empty);
          imageCache.putIfAbsent(
            key,
            () => OneFrameImageStreamCompleter(
              Future.value(ImageInfo(image: image.clone())),
            ),
          );
          cacheKeys.add(key);
        }
        image.dispose();
      });
      Future<void> render({double scale = 1, bool light = false}) async {
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: music,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.build(
                light ? AppColors.light : AppColors.dark,
                fontFamily: 'NotoSans',
              ),
              locale: const Locale('id'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  disableAnimations: true,
                  textScaler: TextScaler.linear(scale),
                ),
                child: child!,
              ),
              home: const Scaffold(bottomNavigationBar: MusicMiniPlayer()),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await render();
      final loc = AppLocalizations.of(
        tester.element(find.byType(MusicMiniPlayer)),
      );
      openMusicSettings(tester.element(find.byType(MusicMiniPlayer)), music);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Audio & pemutaran'));
      await tester.pumpAndSettle();
      expect(find.text(loc.musicAudioSources), findsOneWidget);
      final resume = find.text('Lanjutkan sesi terakhir');
      await tester.ensureVisible(resume);
      await tester.tap(resume);
      await tester.pumpAndSettle();
      expect(music.preferences.resumeSession, isFalse);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await music.start([song], 0);
      final player = TestTransport.attach(music);
      music.transportRates(player, [.5, 1, 1.5, 2]);
      expect(music.history, isEmpty);
      music.transportUpdate(player, 1, 26500, 210000);
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      expect(find.byType(WebViewWidget, skipOffstage: false), findsNothing);
      final cover = tester.getRect(find.byType(MusicArtDesign));
      expect(cover.width, greaterThan(280));
      expect(cover.width, cover.height);
      expect(
        cover.bottom,
        lessThanOrEqualTo(tester.getTopLeft(find.text(song.title)).dy),
      );
      expect(find.byType(Slider), findsOneWidget);
      expect(find.text('Nova Music · YouTube'), findsOneWidget);
      expect(find.text(loc.musicOpenYouTubeMusic), findsNothing);
      await captureNova(tester, 'music-cover');
      await tester.tap(find.byTooltip(loc.musicPlayerSpeed));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1,5×'));
      await tester.pumpAndSettle();
      expect(player.calls.last, 'speed:1.5');
      music.transportRateChanged(player, 1.5);
      await tester.tap(find.byTooltip(loc.musicFavorite));
      await tester.pumpAndSettle();
      expect(music.liked(song), isTrue);
      await tester.tap(find.byTooltip(loc.musicTrackMenu));
      await tester.pumpAndSettle();
      expect(find.text('Pilih file audio'), findsNothing);
      expect(find.text('Ganti file audio'), findsNothing);
      expect(find.text('Hapus salinan lokal'), findsNothing);
      expect(find.text(loc.musicWatchYouTube), findsOneWidget);
      expect(music.playing, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(loc.musicLyrics));
      await tester.pumpAndSettle();
      expect(find.text('Kota menyala di ujung rel'), findsOneWidget);
      final verse = tester.element(find.text('Kota menyala di ujung rel'));
      expect(DefaultTextStyle.of(verse).style.fontFamily, 'NotoSans');
      await captureNova(tester, 'music-synced');
      await tester.tap(find.byIcon(Icons.queue_music_rounded).last);
      await tester.pumpAndSettle();
      expect(find.text(loc.imRelated), findsOneWidget);
      expect(find.byType(WebViewWidget, skipOffstage: false), findsNothing);
      await tester.tap(find.byTooltip(loc.dlPause));
      await tester.pump();
      expect(player.calls.last, 'pause');
      music.transportUpdate(player, 2, 26500, 210000);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(loc.musicPlay));
      await tester.pump();
      expect(player.calls.last, 'play');
      music.transportUpdate(player, 1, 27000, 210000);
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.queue_music_rounded).last);
      await tester.pumpAndSettle();
      tester.view.physicalSize = const Size(812, 375);
      await render(light: true);
      expect(
        tester.getRect(find.byType(MusicArtDesign)).right,
        lessThan(tester.getCenter(find.byType(Slider)).dx),
      );
      await captureNova(tester, 'music-landscape');
      tester.view.physicalSize = const Size(320, 640);
      await render(scale: 1.8);
      expect(find.byType(MusicArtDesign), findsOneWidget);
      await captureNova(tester, 'music-small');
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsNothing);
      expect(music.playing, isTrue);
      expect(player.calls, isNot(contains('close')));
      music.transportUpdate(player, 1, 28000, 210000);
      expect(music.position.value, 28000);
      expect(music.playCounts[song.id], 1);
      await tester.tap(find.text(song.title));
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      expect(find.byType(WebViewWidget, skipOffstage: false), findsNothing);
      await music.stop();
      await tester.pumpAndSettle();
      expect(player.calls.last, 'close');
      expect(find.byType(MusicFullPlayer), findsNothing);
      tester.view.physicalSize = const Size(375, 812);
      await render();
      bridge.unavailable = true;
      await music.start([song], 0);
      await tester.pumpAndSettle();
      expect(find.text('Putar dengan…'), findsNothing);
      expect(find.text('Pilih file audio'), findsNothing);
      expect(find.byType(WebViewWidget, skipOffstage: false), findsNothing);
      expect(find.byType(MusicArtDesign), findsOneWidget);
      expect(music.failed, isTrue);
      expect(find.textContaining(loc.musicAudioSources), findsOneWidget);
      expect(find.text(loc.musicOpenYouTubeMusic), findsOneWidget);
      await captureNova(tester, 'music-youtube-audio-failure');
      await music.stop();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
