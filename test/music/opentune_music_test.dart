import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_theme.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/music.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'music_fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'disconnect pauses the remote session and retired playback cannot restart',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final box = await Hive.openBox('opentune_ios', bytes: Uint8List(0));
      final playback = FocusBridge();
      final music = MusicController(
        storage: box,
        playback: playback,
        repository: FixtureRepository(),
      );
      addTearDown(() async {
        music.dispose();
        await box.close();
      });
      await music.start(soundtracks(), 0);
      final frame = TestTransport.playing(music, position: 30000);
      playback.updates.add({
        'request': music.playbackRequest,
        'youtubeCommand': 'disconnected',
      });
      await tester.pump();
      expect(music.playing, isFalse);
      expect(frame.calls.last, 'pause');
      expect(playback.commands.last.$1, 'releaseFocus');
      music.transportUpdate(frame, 2, 30000, 192000);
      music.transportUpdate(frame, 1, 30500, 192000);
      expect(music.playing, isFalse);
      expect(music.loading, isFalse);
      music.closeTransport(music.playbackRequest);
      music.transportUpdate(frame, 1, 31000, 192000);
      await tester.pump();
      expect(music.position.value, 30000);
      expect(music.playing, isFalse);
      expect(music.needsPlayerPresentation, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
    timeout: const Timeout(Duration(seconds: 10)),
  );

  group('OpenTune Music Core Engine & Coordination', () {
    late Directory dir;
    late Box box;
    late FocusBridge playback;
    late MusicController music;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('nova-opentune');
      Hive.init(dir.path);
      box = await Hive.openBox('opentune_test');
      playback = FocusBridge();
      currentUserSettings = SettingsModal.fromMap({});
      appTheme = AppColors.dark;
      music = MusicController(
        storage: box,
        playback: playback,
        repository: FixtureRepository(),
      );
    });

    tearDown(() async {
      music.dispose();
      await Hive.close();
      await dir.delete(recursive: true);
    });

    test(
      'LyricsService parses LRC timestamps and binary-searches active line',
      () {
        const sample = '''
[00:10.50] First line
[00:20.00] Second line
[00:35.25] Third line
''';
        final lines = LyricsService.parseLrc(sample);
        expect(lines.length, 3);
        expect(lines[0].timeMs, 10500);
        expect(lines[2].timeMs, 35250);

        final data = LyricsData(
          trackId: 't1',
          source: 'LrcLib',
          syncedLines: lines,
        );
        expect(data.activeLineIndex(5000), -1);
        expect(data.activeLineIndex(10500), 0);
        expect(data.activeLineIndex(25000), 1);
        expect(data.activeLineIndex(40000), 2);
        // Offset shifts active window cleanly
        expect(data.activeLineIndex(19500, offsetMs: 600), 1);
      },
    );

    test('MusicRecommendationEngine builds Speed Dial and spreads artists with gap', () {
      final tracks = [
        for (final (i, artist) in ['A', 'A', 'B', 'C', 'D'].indexed)
          testVideo(
            'vid0000000${i + 1}',
            title: 'Demo ${i + 1}',
            artist: 'Studio $artist',
          ),
      ];
      final dial = MusicRecommendationEngine.buildSpeedDial(
        history: [tracks[0], tracks[2]],
        favorites: [tracks[3]],
        playCounts: {'vid00000001': 10},
        fallbackTrending: tracks,
      );
      expect(dial.length, 5);
      expect(dial.first.id, 'vid00000001');

      final spread = MusicRecommendationEngine.spreadByArtist(tracks, seed: 42);
      expect(spread.length, 5);
      final positions = [
        for (var i = 0; i < spread.length; i++)
          if (spread[i].artist == 'Studio A') i,
      ];
      expect(positions.last - positions.first, greaterThan(1));
    });

    test(
      'radio deduplicates rehydrated results and excludes queued videos',
      () {
        final playing = testVideo('video000001');
        final queued = testVideo('video000002');
        final pick = testVideo('video000003');
        final related = [
          queued,
          testVideo(playing.id),
          pick,
          testVideo(pick.id),
        ];
        final picks = MusicRecommendationEngine.queueRecommendations(
          current: playing,
          queue: [playing, queued],
          related: related,
        );
        expect(picks, [pick]);
        expect(related.first, same(queued));
      },
    );

    test('MediaAudioCoordinator pauses video on music claim and pauses music on video claim', () async {
      var videoPaused = false;
      var musicPaused = false;
      final coord = MediaAudioCoordinator.instance;
      coord.registerVideoPauser(() async => videoPaused = true);
      coord.registerMusicPauser(() async => musicPaused = true);

      await coord.claimForMusic();
      expect(videoPaused, isTrue);
      expect(coord.activeOwner, MediaAudioOwner.music);

      await coord.claimForVideo();
      expect(musicPaused, isTrue);
      expect(coord.activeOwner, MediaAudioOwner.video);

      coord.registerVideoPauser(null);
      coord.registerMusicPauser(null);
      coord.release(MediaAudioOwner.video);
    });

    test('MusicController supports playNext, reorderQueue, clearUpNext, SleepTimer, playlists', () async {
      final t1 = testVideo('video000001');
      final t2 = testVideo('video000002');
      final t3 = testVideo('video000003');
      await music.start([t1, t2], 0);
      await music.playNext(t3);
      expect(music.queue, [t1, t3, t2]);
      await music.reorderQueue(2, 1);
      expect(music.queue, [t1, t2, t3]);
      await music.clearUpNext();
      expect(music.queue, [t1]);
      music.setSleepTimer(const Duration(minutes: 15));
      expect(music.sleepTimer.value.active, isTrue);
      music.cancelSleepTimer();
      expect(music.sleepTimer.value.active, isFalse);

      // Playlist CRUD
      music.createPlaylist('Focus', [t1]);
      music.renamePlaylist('Focus', 'Deep Focus');
      expect(music.playlists.containsKey('Deep Focus'), isTrue);
      music.deletePlaylist('Deep Focus');
      expect(music.playlists.containsKey('Deep Focus'), isFalse);
    });

    test('disconnect preference travels with focus and history can be cleared while playing', () async {
      final song = testVideo('video000001');
      music.preferences.pauseOnDisconnect = false;
      await music.start([song], 0);
      final frame = TestTransport.playing(music);
      final claim =
          playback.commands.lastWhere((c) => c.$1 == 'acquireFocus').$2 as Map;
      expect(claim['pauseOnDisconnect'], isFalse);
      expect(claim['request'], music.playbackRequest);
      expect(music.history.single, same(song));
      expect(music.playCounts[song.id], 1);
      expect(await music.clearHistory(), isTrue);
      music.transportUpdate(frame, 1, 6000, 210000);
      expect(music.history, isEmpty);
      expect(music.playCounts, isEmpty);
      expect(music.current, song);
      expect(music.playing, isTrue);
    });

    test('restart preserves duplicate occurrence, playlist, favorite and paused position', () async {
      final song = testVideo('video000001');
      final other = testVideo('video000002');
      await music.start([other, song, song], 2);
      music.favorite(song);
      music.createPlaylist('Night', music.queue);
      TestTransport.playing(music, position: 42123);
      await music.toggleShuffle();
      await music.cycleRepeat();
      await music.cycleRepeat();
      music.closeTransport(music.playbackRequest);
      await box.flush();
      final engine = FocusBridge();
      final restored = MusicController(
        playback: engine,
        storage: box,
        repository: FixtureRepository(),
      );
      addTearDown(restored.dispose);
      expect(engine.commands, isEmpty);
      expect(restored.current?.id, song.id);
      expect(restored.playing, isFalse);
      final ids = [other.id, song.id, song.id];
      expect(restored.queue.map((t) => t.id), ids);
      expect(restored.index, 2);
      expect(restored.position.value, 42123);
      expect(restored.favorites.single.id, song.id);
      expect(restored.playlists['Night']?.map((t) => t.id), ids);
      expect(restored.history.single.id, song.id);
      expect(restored.canAttachTransport, isFalse);
      expect(restored.shuffle, isTrue);
      expect(restored.repeat, 2);
      await restored.seek(16543);
      expect(engine.commands, isEmpty);
      await restored.toggle();
      expect(restored.position.value, 16543);
      expect(restored.needsPlayerPresentation, isTrue);
      expect(restored.playing, isFalse);
      expect(restored.playCounts[song.id], 1);
      final frame = TestTransport.attach(restored);
      restored.transportUpdate(frame, 1, 16543, 210000);
      expect(restored.playing, isTrue);
      expect(restored.index, 2);
      expect(restored.playCounts[song.id], 1);
      restored.favorite(song);
      expect(restored.favorites, isEmpty);
      expect(restored.playlists['Night']?.map((t) => t.id), ids);
    });

    test('shuffled autoplay extends only the last unplayed item', () async {
      final [first, second] = soundtracks();
      final recommendation = testVideo('video000003');
      await music.start([first, second], 1);
      await music.toggleShuffle();
      music.relatedNotifier.value = [first, recommendation];
      TestTransport.playing(music);
      expect(music.queue, [first, second]);
      await music.next();
      expect(music.current, same(first));
      music.relatedNotifier.value = [second, recommendation];
      TestTransport.playing(music);
      expect(music.queue, [first, second, recommendation]);
      await music.next();
      expect(music.current, same(recommendation));
    });

    test(
      'turning off autoplay keeps manual songs and promoted recommendations',
      () async {
        final [first, promoted] = soundtracks();
        final queued = testVideo('video000003');
        final extra = testVideo('video000004');
        await music.start([first], 0);
        music.relatedNotifier.value = [promoted, extra];
        TestTransport.playing(music);
        expect(music.queue, containsAll([promoted, extra]));
        await music.playNext(promoted);
        await music.append(queued);
        music.setAutoplay(false);
        expect(music.queue, [first, promoted, queued]);
        expect(music.current, first);
      },
    );

    test('stale native interruptions cannot pause a different video', () async {
      await music.start(soundtracks(), 0);
      final old = music.playbackRequest;
      TestTransport.playing(music);
      await music.next();
      final active = TestTransport.playing(music, position: 8000);
      void interrupt(int request) => playback.updates.add({
        'request': request,
        'youtubeCommand': 'interruptionBegan',
      });
      interrupt(old);
      await Future<void>.delayed(Duration.zero);
      expect(music.playing, isTrue);
      expect(active.calls, ['play']);
      interrupt(music.playbackRequest);
      await Future<void>.delayed(Duration.zero);
      expect(music.playing, isFalse);
      expect(active.calls.last, 'pause');
      expect(music.position.value, 8000);
    });

    test(
      'disposing a transport gates the next controller until close',
      () async {
        await music.start(soundtracks(), 0);
        final closing = Completer<void>();
        final old = TestTransport.playing(music)..closing = closing;
        music.dispose();
        playback = FocusBridge();
        music = MusicController(
          storage: box,
          playback: playback,
          repository: FixtureRepository(),
        );
        final next = music.start(soundtracks(), 1);
        await pumpEventQueue();
        expect(music.canAttachTransport, isFalse);
        expect(playback.commands, isEmpty);
        expect(old.calls, ['play', 'close']);
        closing.complete();
        await next;
        TestTransport.playing(music, position: 23000);
        music.transportUpdate(old, 1, 45000, 192000);
        expect(music.position.value, 23000);
        expect(music.playing, isTrue);
      },
    );

    testWidgets(
      'MusicFullPlayer switches panes (Player -> Lyrics -> Up Next) cleanly',
      (tester) async {
        final memBox = await Hive.openBox(
          'opentune_widget',
          bytes: Uint8List(0),
        );
        final widgetMusic = MusicController(
          storage: memBox,
          playback: FocusBridge(),
          repository: FixtureRepository(
            cues: const [
              LyricsLine(timeMs: 0, text: 'First cue'),
              LyricsLine(timeMs: 12000, text: 'Second cue'),
            ],
          ),
        );
        addTearDown(() async {
          widgetMusic.dispose();
          await memBox.close();
        });
        widgetMusic.preferences.dynamicColors = false;
        await widgetMusic.start([
          testVideo('video000001', title: 'Practice track'),
        ], 0);
        TestTransport.playing(widgetMusic);
        widgetMusic.closeTransport(widgetMusic.playbackRequest);
        await widgetMusic.refreshLyrics();
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: widgetMusic,
            child: MaterialApp(
              theme: AppTheme.build(appTheme),
              locale: const Locale('en'),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: const MusicFullPlayer(),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Practice track'), findsAtLeastNWidgets(1));
        expect(find.byTooltip('Lyrics'), findsOneWidget);

        await tester.tap(find.byTooltip('Lyrics'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('First cue'), findsOneWidget);
        await tester.tap(find.text('Second cue'));
        await tester.pumpAndSettle();
        expect(
          widgetMusic.lyricsNotifier.value!.activeLineIndex(
            widgetMusic.position.value,
          ),
          1,
        );

        await tester.tap(find.byTooltip('Up Next (1)'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(widgetMusic.position.value, 12000);
        expect(find.text('Related'), findsOneWidget);
        expect(find.text('Practice track'), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
