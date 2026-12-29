import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_theme.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/music/music.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class _FakePlayback implements MusicPlayback {
  final controller = StreamController<Map>.broadcast(sync: true);
  final commands = <(String, Object?)>[];

  @override
  Stream<Map> get events => controller.stream;

  @override
  Future<void> send(String command, [Object? argument]) async {
    commands.add((command, argument));
    if (command == 'setQueue') {
      final map = argument as Map;
      final tracks = (map['tracks'] as List).cast<Map>();
      final idx = map['index'] as int;
      publish(
        tracks[idx]['id'] as String,
        idx,
        playing: map['paused'] != true,
        position: map['position'] as int,
        repeat: map['repeat'] as int,
        shuffle: map['shuffle'] as bool,
      );
    }
  }

  void publish(
    String id,
    int index, {
    bool playing = true,
    int position = 0,
    int duration = 180000,
    int repeat = 0,
    bool shuffle = false,
    bool lastInOrder = false,
  }) {
    controller.add({
      'lastInOrder': lastInOrder,
      'id': id,
      'index': index,
      'playing': playing,
      'loading': false,
      'position': position,
      'duration': duration,
      'repeat': repeat,
      'shuffle': shuffle,
      'error': null,
    });
  }

  @override
  void dispose() => controller.close();
}

MusicTrack _audio(String id) => MusicTrack.fromStorage({
  'id': id,
  'title': 'Song $id',
  'artist': 'Artist',
  'path': '/artist/$id',
  'seconds': 180,
})!;

MusicTrack _video(String id) => MusicTrack.youtube(
  videoId: id,
  title: 'Video',
  artist: 'Artist',
  seconds: 120,
)!;

void main() {
  group('OpenTune Music Core Engine & Coordination', () {
    late Directory dir;
    late Box box;
    late _FakePlayback playback;
    late MusicController music;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('nova-opentune');
      Hive.init(dir.path);
      box = await Hive.openBox('opentune_test');
      playback = _FakePlayback();
      currentUserSettings = SettingsModal.fromMap({});
      appTheme = AppColors.dark;
      music = MusicController(
        storage: box,
        playback: playback,
        catalog: MusicCatalog(
          client: MockClient((_) async => http.Response('{"data":[]}', 200)),
        ),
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
        MusicTrack.youtube(
          videoId: 'vid00000001',
          title: 'S1',
          artist: 'Aimer',
        )!,
        MusicTrack.youtube(
          videoId: 'vid00000002',
          title: 'S2',
          artist: 'Aimer',
        )!,
        MusicTrack.youtube(
          videoId: 'vid00000003',
          title: 'S3',
          artist: 'YOASOBI',
        )!,
        MusicTrack.youtube(
          videoId: 'vid00000004',
          title: 'S4',
          artist: 'LiSA',
        )!,
        MusicTrack.youtube(
          videoId: 'vid00000005',
          title: 'S5',
          artist: 'Kenshi Yonezu',
        )!,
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
      // Aimer tracks shouldn't be adjacent when 3+ other artists exist
      final aimerIdx = [
        for (var i = 0; i < spread.length; i++)
          if (spread[i].artist == 'Aimer') i,
      ];
      expect((aimerIdx[1] - aimerIdx[0]).abs(), greaterThan(1));
    });

    test('radio deduplicates by provider without hiding a same-ID song', () {
      final playing = _audio('A1');
      final video = _video('video000001');
      final audio = _audio(video.id);
      final related = [video, _audio(playing.id), audio, _audio(audio.id)];
      final picks = MusicRecommendationEngine.queueRecommendations(
        current: playing,
        queue: [playing, video],
        related: related,
      );
      expect(picks, [audio]);
      expect(related.first, same(video));
    });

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
      coord.release(MediaAudioOwner.video);
    });

    test('MusicController supports playNext, reorderQueue, clearUpNext, SleepTimer, playlists', () async {
      final t1 = MusicTrack.fromStorage({
        'id': 'A1',
        'title': 'One',
        'artist': 'Art1',
        'art': '',
        'path': '/1',
        'seconds': 180,
      })!;
      final t2 = MusicTrack.fromStorage({
        'id': 'A2',
        'title': 'Two',
        'artist': 'Art2',
        'art': '',
        'path': '/2',
        'seconds': 180,
      })!;
      final t3 = MusicTrack.fromStorage({
        'id': 'A3',
        'title': 'Three',
        'artist': 'Art3',
        'art': '',
        'path': '/3',
        'seconds': 180,
      })!;

      await music.start([t1, t2], 0);
      await music.playNext(t3);
      expect(music.queue.map((e) => e.id), ['A1', 'A3', 'A2']);

      await music.reorderQueue(2, 1);
      expect(music.queue.map((e) => e.id), ['A1', 'A2', 'A3']);

      await music.clearUpNext();
      expect(music.queue.map((e) => e.id), ['A1']);

      // Sleep timer activation & cancel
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

    test('Audius sends preferences at startup and updates the active audio session', () async {
      final song = MusicTrack.fromStorage({
        'id': 'A1',
        'title': 'Idol',
        'artist': 'YOASOBI',
        'art': '',
        'path': '/1',
        'seconds': 210,
      })!;
      music.setSpeed(1.25);
      music.preferences.pauseOnDisconnect = false;
      music.preferences.normalize = true;
      music.preferences.preloadNext = false;
      music.preferences.resumeOnFocus = false;
      await music.start([song], 0);
      final queue =
          playback.commands.firstWhere((c) => c.$1 == 'setQueue').$2 as Map;
      expect(queue['speed'], 1.25);
      expect(queue['pauseOnDisconnect'], isFalse);
      expect(queue['normalize'], isTrue);
      expect(queue['preloadNext'], isFalse);
      expect(queue['resumeOnFocus'], isFalse);
      music.preferences.normalize = false;
      expect((playback.commands.last.$2 as Map)['normalize'], isFalse);
      music.preferences.preloadNext = true;
      expect((playback.commands.last.$2 as Map)['preloadNext'], isTrue);
      music.preferences.resumeOnFocus = true;
      expect((playback.commands.last.$2 as Map)['resumeOnFocus'], isTrue);
      music.preferences.skipSilence = true;
      expect(playback.commands.last.$1, 'setAudioOptions');
      expect((playback.commands.last.$2 as Map)['skipSilence'], isTrue);
      music.setSpeed(1.5);
      expect((playback.commands.last.$2 as Map)['speed'], 1.5);
      music.clearHistory();
      expect(music.history, isEmpty);
      expect(music.playCounts, isEmpty);
      expect(music.current, song);
    });

    test(
      'Audius restores a paused queue, library and position without starting a decoder',
      () async {
        final song = _audio('A1');
        await music.start([_audio('A2'), song, song], 2);
        music.favorite(song);
        music.createPlaylist('Night', music.queue);
        playback.publish(
          'A1', 2, playing: false, position: 42123, shuffle: true, repeat: 2,
        );
        await box.flush();
        final engine = _FakePlayback();
        final restored = MusicController(
          playback: engine,
          storage: box,
          catalog: MusicCatalog(
            client: MockClient((_) async => fail('No network during restore')),
          ),
        );
        addTearDown(restored.dispose);
        expect(engine.commands, isEmpty);
        expect(restored.current?.id, 'A1');
        expect(restored.playing, isFalse);
        expect(restored.queue.map((t) => t.id), ['A2', 'A1', 'A1']);
        expect(restored.index, 2);
        expect(restored.position.value, 42123);
        expect(restored.favorites.single.id, 'A1');
        expect(restored.playlists['Night']?.map((t) => t.id), ['A2', 'A1', 'A1']);
        expect(restored.history.single.id, 'A1');
        expect(restored.videoCanAttach, isFalse);
        await restored.toggle();
        expect(restored.playing, isTrue);
        expect(engine.commands.single.$1, 'setQueue');
        final request = engine.commands.single.$2 as Map;
        expect(request['position'], 42123);
        expect(request['index'], 2);
        expect(request['shuffle'], isTrue);
        expect(request['repeat'], 2);
        expect(restored.playCounts['A1'], 1);
      },
    );

    test('mixed queues restore by provider and seek before decoder creation', () async {
      const id = '12345678901';
      await music.start([_video(id), _audio(id)], 1);
      playback.publish(id, 0, playing: false, position: 9000);
      final engine = _FakePlayback();
      final restored = MusicController(
        storage: box,
        playback: engine,
        catalog: music.catalog,
      );
      addTearDown(restored.dispose);
      expect(restored.index, 1);
      expect(restored.current?.isAudius, isTrue);
      expect(restored.queue.first.isYouTube, isTrue);
      await restored.seek(16543);
      expect(engine.commands, isEmpty);
      await restored.toggle();
      final request = engine.commands.single.$2 as Map;
      expect(request['position'], 16543);
      expect(request['isolated'], isTrue);
      expect((request['tracks'] as List).single['provider'], 'audius');
      expect(restored.index, 1);
    });

    test('reconnecting a live service follows the current song without replay', () async {
      music.preferences.resumeSession = false;
      final live = {
        'tracks': [_audio('A').toMap(), _audio('B').toMap()],
        'id': 'B',
        'index': 1,
        'request': 123,
        'duration': 180000,
        'position': 48900,
        'repeat': 2,
        'shuffle': false,
        'playing': true,
      };
      playback.controller.add(live);
      expect(music.current?.id, 'B');
      expect(music.queue.first.id, 'A');
      expect(music.position.value, 48900);
      expect(music.playing, isTrue);
      expect(playback.commands, isEmpty);
      await music.start([_audio('C')], 0);
      playback.controller.add(live);
      expect(music.current?.id, 'C');
    });

    test('shuffle autoplay extends the actual final item before playback ends', () async {
      final first = _audio('A');
      final second = _audio('B');
      final recommendation = _audio('C');
      await music.start([first, second], 1);
      music.relatedNotifier.value = [first, recommendation, _video('12345678901')];
      playback.publish('B', 1, playing: false, shuffle: true);
      playback.publish('B', 1, shuffle: true);
      expect(music.queue, [first, second]);
      playback.publish('B', 1, shuffle: true, lastInOrder: true);
      expect(music.queue, [first, second, recommendation]);
      expect(playback.commands.last.$1, 'append');
      expect((playback.commands.last.$2 as Map)['id'], 'C');
    });

    test('turning off autoplay keeps manual songs and promoted recommendations', () async {
      final first = _audio('A');
      final promoted = _audio('B');
      final queued = _audio('D');
      await music.start([first], 0);
      music.relatedNotifier.value = [promoted, _audio('C')];
      playback.publish('A', 0, playing: false);
      playback.publish('A', 0);
      await music.playNext(promoted);
      await music.append(queued);
      music.setAutoplay(false);
      expect(music.queue, [first, promoted, queued]);
      expect(music.current, first);
      expect(playback.commands.last.$1, 'clearUpNext');
      expect(playback.commands.last.$2, [2]);
    });

    test('a late native play event cannot reclaim Watch audio', () async {
      final focus = MediaAudioCoordinator.instance;
      Future<void> watch() async {}
      focus.registerVideoPauser(watch);
      addTearDown(() => focus.unregisterVideoPauser(watch));
      await music.start([_audio('A')], 0);
      await focus.claimForPlayback(watch);
      playback.publish('A', 0, playing: false);
      playback.publish('A', 0);
      expect(music.playing, isFalse);
      expect(focus.activeOwner, MediaAudioOwner.video);
      expect(playback.commands.last.$1, 'pause');
      await focus.finishPlayback(watch);
      expect(playback.commands.last.$1, 'play');
    });

    testWidgets('iOS controls only own live Audius playback', (tester) async {
      const channel = MethodChannel('app.kumaanime/music/remote');
      final messenger = tester.binding.defaultBinaryMessenger;
      final updates = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        updates.add(call);
        return null;
      });
      final storage = await Hive.openBox('ios_remote', bytes: Uint8List(0));
      final engine = _FakePlayback();
      final player = MusicController(
        storage: storage,
        playback: engine,
        catalog: music.catalog,
      );
      Future<void> send(String name, [Object? argument]) async {
        await messenger.handlePlatformMessage(
          channel.name,
          channel.codec.encodeMethodCall(MethodCall(name, argument)),
          null,
        );
        await tester.pump();
      }

      try {
        await player.start([_audio('A'), _audio('B')], 0);
        expect(updates.last.method, 'update');
        expect(updates.last.arguments['id'], 'A');
        expect(updates.last.arguments['canSkip'], isTrue);
        await send('seek', 30000);
        expect(engine.commands.last, ('seek', 30000));
        expect(updates.last.arguments['position'], 30000);
        await send('pause');
        expect(engine.commands.last.$1, 'pause');
        expect(updates.last.arguments['playing'], isFalse);
        await send('play');
        expect(engine.commands.last.$1, 'play');
        engine.publish('A', 0);
        await send('interruptionBegan');
        await send('interruptionEnded', true);
        expect(engine.commands.last.$1, 'play');
        engine.publish('A', 0);
        await send('disconnected');
        expect(engine.commands.last.$1, 'pause');
        await player.start([_video('12345678901')], 0);
        expect(updates.last.method, 'clear');
        final count = engine.commands.length;
        await send('play');
        expect(engine.commands.length, count);
        expect(updates.where((call) => call.method == 'update').every(
          (call) => call.arguments['id'] == 'A',
        ), isTrue);
      } finally {
        player.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        await storage.close();
      }
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
      'MusicFullPlayer switches panes (Player -> Lyrics -> Up Next) cleanly',
      (tester) async {
        final memBox = await Hive.openBox(
          'opentune_widget',
          bytes: Uint8List(0),
        );
        final widgetPlayback = _FakePlayback();
        final widgetMusic = MusicController(
          storage: memBox,
          playback: widgetPlayback,
          catalog: MusicCatalog(
            client: MockClient((_) async => http.Response('{"data":[]}', 200)),
          ),
        );
        addTearDown(() async {
          widgetMusic.dispose();
          await memBox.close();
        });

        final t1 = MusicTrack.fromStorage({
          'id': 'A1',
          'title': 'Idol',
          'artist': 'YOASOBI',
          'art': '',
          'path': '/1',
          'seconds': 210,
        })!;
        await widgetMusic.start([t1], 0);
        widgetMusic.lyricsNotifier.value = const LyricsData(
          trackId: 'A1',
          source: 'LrcLib',
          syncedLines: [
            LyricsLine(timeMs: 0, text: 'Muteki no egao de arasu media'),
            LyricsLine(timeMs: 12000, text: 'Shiritai sono himitsu mysterious'),
          ],
        );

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
        expect(find.text('Idol'), findsAtLeastNWidgets(1));
        expect(find.byTooltip('Lyrics'), findsOneWidget);

        await tester.tap(find.byTooltip('Lyrics'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Muteki no egao de arasu media'), findsOneWidget);

        await tester.tap(find.byTooltip('Up Next (1)'));
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text('Related'), findsOneWidget);
      },
    );
  });
}
