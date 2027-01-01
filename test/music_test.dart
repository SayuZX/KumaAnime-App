import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/features/music/services/daily_mixes.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/models/widgets/tabStage.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'music/music_fixtures.dart';
import 'nova_capture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await SeasonalCalendar.load();
  });
  late Directory dir;
  late Box box;
  late MusicController controller;
  late FocusBridge playback;
  final requests = <Uri>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nova-music');
    Hive.init(dir.path);
    box = await Hive.openBox('library');
    requests.clear();
    playback = FocusBridge();
    controller = MusicController(
      storage: box,
      playback: playback,
      repository: FixtureRepository(),
    );
    currentUserSettings = SettingsModal.fromMap({});
    appTheme = AppColors.dark;
  });
  tearDown(() async {
    controller.dispose();
    await Hive.close();
    await dir.delete(recursive: true);
  });

  test(
    'legacy edge-to-edge appearance migrates to classic full bleed',
    () async {
      await box.put('music.playerStyle', 'edgeToEdge');
      final legacy = MusicController(
        storage: box,
        playback: FocusBridge(),
        repository: FixtureRepository(),
      );
      addTearDown(legacy.dispose);
      expect(legacy.playerStyle, MusicPlayerStyle.classic);
      expect(legacy.preferences.fullBleed, isTrue);
    },
  );

  MusicRepository youtubeRepository() => FixtureRepository(
    dataApi: YouTubeDataApiClient(
      apiKey: 'test_key',
      client: MockClient((request) async {
        final uri = request.url;
        expect(uri.host, 'youtube.googleapis.com');
        requests.add(uri);
        final items = switch (uri.pathSegments.last) {
          'videos' => [
            for (final id in ['A', 'B'])
              {
                'id': 'soundtrack$id',
                'snippet': {
                  'title': 'Soundtrack $id',
                  'categoryId': '10',
                  'channelTitle': 'Studio - Topic',
                  'channelId': 'UCStudio',
                },
                'contentDetails': {'duration': 'PT3M12S'},
                'status': {'embeddable': true, 'privacyStatus': 'public'},
              },
          ],
          'search' => [
            for (final id in ['A', 'A', 'B'])
              {
                'id': {'videoId': 'soundtrack$id'},
              },
          ],
          'playlists' => [
            for (final private in [
              if (!uri.queryParameters.containsKey('id')) true,
              false,
            ])
              {
                'id': private ? 'PLHidden' : 'PLSound',
                'snippet': {
                  'title': private ? 'Private list' : 'Anime radio',
                  'channelTitle': 'Studio',
                },
                'status': {'privacyStatus': private ? 'private' : 'public'},
                'contentDetails': {'itemCount': 2},
              },
          ],
          'playlistItems' => [
            for (final (position, id) in ['B', 'A'].indexed)
              {
                'snippet': {'position': position},
                'status': {'privacyStatus': 'public'},
                'contentDetails': {'videoId': 'soundtrack$id'},
              },
          ],
          _ => fail('Unexpected YouTube resource: ${uri.path}'),
        };
        return http.Response(jsonEncode({'items': items}), 200);
      }),
    ),
  );

  test('catalog encodes queries, coalesces identical searches and deduplicates results', () async {
    final repository = youtubeRepository();
    addTearDown(repository.dispose);
    final results = await Future.wait([
      repository.loadShelfTracks(' ost & rock '),
      repository.loadShelfTracks('ost & rock'),
    ]);
    for (final tracks in results) {
      expect(tracks.map((t) => t.id), ['soundtrackA', 'soundtrackB']);
      expect(
        tracks.first.source,
        Uri.https('www.youtube.com', '/watch', {'v': 'soundtrackA'}),
      );
    }
    await repository.loadShelfTracks('ost & rock');
    expect(requests.map((u) => u.pathSegments.last), ['search', 'videos']);
    expect(requests.first.queryParameters['q'], 'ost & rock');
    expect(requests.first.queryParameters['regionCode'], 'ID');
    expect(requests.first.queryParameters['videoCategoryId'], '10');
  });

  test('queue edits retain the active frame and history requires confirmed playback', () async {
    final tracks = soundtracks();
    await controller.start(tracks, 1);
    final frame = TestTransport.attach(controller);
    expect(controller.history, isEmpty);
    await controller.remove(0);
    controller.transportUpdate(frame, 1, 50000, 192000);
    expect(controller.current, same(tracks.last));
    expect(controller.index, 0);
    expect(controller.position.value, 50000);
    await controller.append(tracks.first);
    await controller.append(tracks.first);
    expect(controller.queue, [tracks.last, tracks.first]);
    await controller.next();
    expect(controller.history, [tracks.last]);
    final active = TestTransport.playing(controller);
    expect(controller.history, [tracks.first, tracks.last]);
    await controller.stop();
    controller.transportUpdate(active, 1, 60000, 192000);
    expect(controller.current, isNull);
    expect(controller.playing, isFalse);
  });

  test(
    'calls and voice notes resume only the interrupted track at its retained position',
    () async {
      final sessions = AudioSessionManager.instance;
      await controller.playCollection(soundtracks());
      final frame = TestTransport.playing(controller, position: 12000);
      final call = (await sessions.acquire(AudioUse.call))!;
      addTearDown(call.release);
      expect(controller.playing, isFalse);
      controller.transportUpdate(frame, 1, 12400, 192000);
      expect(frame.calls.last, 'pause');
      await call.release();
      expect(controller.loading, isTrue);
      expect(frame.calls.last, 'play');
      expect(controller.position.value, 12000);
      controller.transportUpdate(frame, 1, 13000, 192000);
      expect(controller.playing, isTrue);
      final note = (await sessions.acquire(
        AudioUse.voiceNote,
        onInterrupt: () async {},
      ))!;
      addTearDown(note.release);
      await controller.seek(16000);
      expect(frame.calls.last, 'seek:16000');
      await note.release();
      expect(frame.calls.last, 'play');
      expect(controller.position.value, 16000);
      controller.transportUpdate(frame, 1, 16500, 192000);
      expect(controller.playing, isTrue);
      expect(frame.calls.where((c) => c == 'play'), hasLength(3));
      expect(controller.playCounts[controller.current!.id], 1);
    },
  );

  test(
    'Watch exit resumes confirmed playback unless explicitly paused',
    () async {
      final focus = MediaAudioCoordinator.instance;
      Future<void> watch() async {}
      focus.registerVideoPauser(watch);
      addTearDown(() => focus.unregisterVideoPauser(watch));
      await controller.playCollection(soundtracks());
      final frame = TestTransport.playing(controller, position: 23000);
      expect(await focus.claimForPlayback(watch), isTrue);
      expect(controller.playing, isFalse);
      expect(frame.calls.last, 'pause');
      controller.transportUpdate(frame, 1, 23100, 192000);
      expect(focus.activeOwner, MediaAudioOwner.video);
      await focus.finishPlayback(watch);
      expect(controller.position.value, 23000);
      expect(controller.loading, isTrue);
      expect(frame.calls.last, 'play');
      controller.transportUpdate(frame, 1, 24000, 192000);
      await focus.claimForPlayback(watch);
      await controller.pause();
      await focus.finishPlayback(watch);
      expect(frame.calls.where((c) => c == 'play'), hasLength(2));
      expect(controller.playing, isFalse);
      expect(controller.playCounts['soundtrackA'], 1);
    },
  );

  test('a hidden YouTube session is never resumed by Watch', () async {
    final focus = MediaAudioCoordinator.instance;
    Future<void> watch() async {}
    focus.registerVideoPauser(watch);
    addTearDown(() => focus.unregisterVideoPauser(watch));
    final frame = TestTransport();
    await controller.start([testVideo('video000082')], 0);
    controller.attachTransport(controller.playbackRequest, frame);
    controller.transportReady(frame);
    controller.transportUpdate(frame, 1, 12300, 210000);
    await focus.claimForPlayback(watch);
    controller.closeTransport(controller.playbackRequest);
    await focus.finishPlayback(watch);
    expect(frame.calls, ['play', 'pause', 'close']);
    expect(controller.needsPlayerPresentation, isFalse);
    expect(controller.playing, isFalse);
    expect(
      playback.commands.map((c) => c.$1),
      everyElement(isIn(['acquireFocus', 'releaseFocus'])),
    );
  });

  test(
    'interruption while starting cannot be reclaimed by a late start',
    () async {
      final focus = MediaAudioCoordinator.instance;
      Future<void> watch() async {}
      focus.registerVideoPauser(watch);
      addTearDown(() => focus.unregisterVideoPauser(watch));
      final pending = controller.start(soundtracks(), 0);
      expect(await focus.claimForPlayback(watch), isTrue);
      await pending;
      expect(focus.activeOwner, MediaAudioOwner.video);
      expect(controller.playing, isFalse);
      expect(controller.needsPlayerPresentation, isFalse);
      await focus.finishPlayback(watch);
      expect(controller.playing, isFalse);
    },
  );

  test('offline recovery retains progress, retries once and respects explicit pause', () async {
    await controller.start(soundtracks(), 0);
    final old = controller.playbackRequest;
    final frame = TestTransport.playing(controller, position: 23456);
    void disconnect() {
      playback.updates.add({'online': false});
      controller.transportUnavailable(controller.playbackRequest);
    }

    disconnect();
    expect(controller.failed, isTrue);
    expect(frame.calls.last, 'close');
    playback.updates.add({'online': true});
    await Future<void>.delayed(Duration.zero);
    final retry = controller.playbackRequest;
    expect(retry, isNot(old));
    expect(controller.position.value, 23456);
    expect(controller.playing, isFalse);
    playback.updates.add({'online': true});
    await Future<void>.delayed(Duration.zero);
    expect(controller.playbackRequest, retry);
    TestTransport.playing(controller, position: 24000);
    expect(controller.playCounts['soundtrackA'], 1);
    disconnect();
    await controller.pause();
    playback.updates.add({'online': true});
    await Future<void>.delayed(Duration.zero);
    expect(controller.playing, isFalse);
    expect(controller.failed, isTrue);
    await controller.toggle();
    expect(controller.position.value, 24000);
    expect(controller.needsPlayerPresentation, isTrue);
  });

  test(
    'collection shuffle prioritizes play next and play all resets the order',
    () async {
      final tracks = soundtracks();
      await controller.playCollection(tracks, shuffled: true);
      expect(controller.shuffle, isTrue);
      expect(controller.queue, tracks);
      final next = tracks[1 - controller.index];
      await controller.playNext(next);
      await controller.next();
      expect(controller.current, same(next));
      await controller.playCollection(tracks);
      expect(controller.shuffle, isFalse);
      expect(controller.current, same(tracks.first));
    },
  );

  test('disabling session restoration drops the checkpoint without erasing the library', () async {
    final track = testVideo('video000085');
    await controller.start([track], 0);
    final frame = TestTransport();
    controller.attachTransport(controller.playbackRequest, frame);
    controller.transportReady(frame);
    controller.transportUpdate(frame, 1, 61000, 180000);
    controller.preferences.resumeSession = false;
    await box.flush();
    final restored = MusicController(
      storage: box,
      playback: FocusBridge(),
      repository: FixtureRepository(),
    );
    addTearDown(restored.dispose);
    expect(restored.current, isNull);
    expect(restored.history.single.id, track.id);
  });

  test(
    'shuffle clears unplayed occurrences, not the physical suffix',
    () async {
      final first = testVideo('video000077');
      final last = testVideo('video000078');
      await controller.start([first, ...soundtracks(), last], 3);
      await controller.toggleShuffle();
      expect(controller.current, same(last));
      expect(controller.hasUpcoming, isTrue);
      await controller.playNext(first);
      await controller.next();
      expect(controller.current, same(first));
      await controller.clearUpNext();
      expect(controller.hasUpcoming, isFalse);
      expect(controller.queue, [last, first]);
      expect(
        playback.commands.map((c) => c.$1),
        everyElement(isIn(['acquireFocus', 'releaseFocus'])),
      );
      await controller.previous();
      expect(controller.current, same(last));
      await controller.next();
      expect(controller.current, same(first));
    },
  );

  test('a pending transport close gates every competing selection', () async {
    final tracks = soundtracks();
    final frame = TestTransport()..closing = Completer<void>();
    await controller.start([testVideo('video000099')], 0);
    controller.attachTransport(controller.playbackRequest, frame);
    controller.transportReady(frame);
    controller.transportUpdate(frame, 1, 5000, 210000);
    final first = controller.start(tracks, 0);
    final second = controller.start(tracks, 1);
    await Future<void>.delayed(Duration.zero);
    expect(controller.canAttachTransport, isFalse);
    frame.closing!.complete();
    await Future.wait([first, second]);
    expect(controller.current, same(tracks.last));
    expect(controller.index, 1);
    expect(frame.calls, ['play', 'close']);
    final active = TestTransport.playing(controller);
    controller.transportUpdate(frame, 0, 210000, 210000);
    expect(controller.current, same(tracks.last));
    expect(active.calls, ['play']);
  });

  test('manual pause rejects late YouTube play and end after a call', () async {
    final first = testVideo('video000090');
    final frame = TestTransport();
    await controller.start([first, testVideo('video000091')], 0);
    controller.attachTransport(controller.playbackRequest, frame);
    controller.transportReady(frame);
    controller.transportUpdate(frame, 1, 9500, 210000);
    final call = (await AudioSessionManager.instance.acquire(AudioUse.call))!;
    addTearDown(call.release);
    await controller.pause();
    await call.release();
    controller.transportUpdate(frame, 1, 9800, 210000);
    controller.transportUpdate(frame, 0, 210000, 210000);
    expect(frame.calls, ['play', 'pause', 'pause']);
    expect(controller.playing, isFalse);
    expect(controller.current, same(first));
    expect(controller.position.value, 9500);
    await controller.toggle();
    expect(frame.calls.last, 'play');
  });

  test(
    'repeat and autoplay only discard unplayed automatic YouTube tracks',
    () async {
      final a = testVideo('video000030');
      final b = testVideo('video000031');
      final c = testVideo('video000032');
      final frame = TestTransport();
      await controller.start([a], 0);
      await controller.toggleShuffle();
      controller.attachTransport(controller.playbackRequest, frame);
      controller.transportReady(frame);
      controller.relatedNotifier.value = [b, c];
      controller.transportUpdate(frame, 1, 2000, 210000);
      expect(controller.current, same(a));
      expect(controller.queue.skip(1), unorderedEquals([b, c]));
      controller.setAutoplay(false);
      expect(controller.queue, [a]);
      controller.setAutoplay(true);
      await controller.playNext(c);
      await controller.cycleRepeat();
      expect(controller.queue, [a, c]);
      controller.transportUpdate(frame, 0, 210000, 210000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, same(a));
      expect(controller.position.value, 0);
      await controller.cycleRepeat();
      final replay = TestTransport();
      controller.attachTransport(controller.playbackRequest, replay);
      controller.transportReady(replay);
      controller.transportUpdate(replay, 1, 1000, 210000);
      controller.transportUpdate(replay, 0, 210000, 210000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, same(c));
      final last = TestTransport();
      controller.attachTransport(controller.playbackRequest, last);
      controller.transportReady(last);
      controller.transportUpdate(last, 1, 1000, 210000);
      controller.transportUpdate(last, 0, 210000, 210000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, same(a));
      expect(
        playback.commands.map((c) => c.$1),
        everyElement(isIn(['acquireFocus', 'releaseFocus'])),
      );
    },
  );

  test(
    'playlist advances without opening a new player or claiming autoplay early',
    () async {
      final tracks = soundtracks();
      final video = testVideo('video000001');
      await controller.start(tracks, 0);
      await controller.playNext(video);
      final first = TestTransport.playing(controller);
      controller.transportUpdate(first, 0, 192000, 192000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, same(video));
      expect(controller.needsPlayerPresentation, isFalse);
      expect(controller.playing, isFalse);
      expect(controller.history.single, same(tracks.first));
      final player = TestTransport.attach(controller);
      expect(player.calls, ['play']);
      expect(controller.playing, isFalse);
      controller.transportUpdate(player, 1, 5000, 200000);
      expect(controller.position.value, 5000);
      expect(controller.duration, 200000);
      expect(controller.playing, isTrue);
      expect(controller.history.first, same(video));
      await controller.previous();
      expect(player.calls.last, 'seek:0');
      await controller.seek(999999);
      expect(player.calls.last, 'seek:200000');
      controller.transportUpdate(player, 0, 200000, 200000);
      await Future<void>.delayed(Duration.zero);
      expect(player.calls.last, 'close');
      expect(controller.current, same(tracks.last));
      expect(controller.playing, isFalse);
      TestTransport.playing(controller);
      controller.transportUpdate(player, 2, 1200, 200000);
      expect(controller.playing, isTrue);
      expect(controller.position.value, 0);
    },
  );

  test(
    'late callbacks cannot replace a restarted session for the same video',
    () async {
      final tracks = soundtracks();
      await controller.start(tracks, 0);
      final request = controller.playbackRequest;
      final old = TestTransport.playing(controller);
      await controller.start(tracks, 0);
      TestTransport.playing(controller);
      controller.transportUnavailable(request);
      controller.transportUpdate(old, 2, 34000, 192000);
      controller.transportUpdate(old, 0, 192000, 192000);
      expect(controller.current, same(tracks.first));
      expect(controller.position.value, 0);
      expect(controller.playing, isTrue);
      expect(controller.failed, isFalse);
      expect(controller.history.single, same(tracks.first));
    },
  );

  test('closing the transport pauses the session and stale callbacks cannot revive it', () async {
    final track = testVideo('video000002');
    final player = TestTransport();
    await controller.start([track], 0);
    final first = controller.playbackRequest;
    controller.attachTransport(first, player);
    controller.transportReady(player);
    controller.transportUpdate(player, 1, 4100, 199000);
    controller.closeTransport(first);
    controller.transportUpdate(player, 1, 6300, 199000);
    expect(player.calls.last, 'close');
    expect(controller.playing, isFalse);
    expect(controller.loading, isFalse);
    expect(controller.position.value, 4100);
    expect(controller.needsPlayerPresentation, isFalse);
    await controller.toggle();
    expect(controller.needsPlayerPresentation, isTrue);
    expect(controller.attachTransport(first, player), isFalse);
    final second = TestTransport();
    controller.attachTransport(controller.playbackRequest, second);
    controller.transportReady(second);
    controller.transportUpdate(second, 1, 4500, 199000);
    controller.transportUnavailable(first);
    expect(controller.failed, isFalse);
    await controller.stop();
    controller.transportUpdate(second, 1, 7000, 199000);
    expect(controller.current, isNull);
    expect(controller.playing, isFalse);
  });

  test(
    'speeds follow reported capabilities, not the previous player',
    () async {
      final frame = TestTransport();
      await controller.start([
        testVideo('video000007'),
        testVideo('video000008'),
      ], 0);
      controller.attachTransport(controller.playbackRequest, frame);
      controller.transportRates(frame, [1, .5, 1.5, 1.5]);
      controller.transportReady(frame);
      controller.setSpeed(1.25);
      expect(frame.calls, ['play']);
      controller.setSpeed(1.5);
      expect(frame.calls.last, 'speed:1.5');
      controller.transportRateChanged(frame, 1.5);
      expect(controller.speed, 1.5);
      await controller.next();
      controller.transportRates(frame, [1, 2]);
      expect(controller.speeds, isEmpty);
      final next = TestTransport();
      controller.attachTransport(controller.playbackRequest, next);
      controller.transportRates(next, [1, 1.5]);
      controller.transportReady(next);
      expect(next.calls, ['speed:1.5', 'play']);
    },
  );

  test(
    'resume uses decoder duration when catalog duration was unknown',
    () async {
      final song = MusicTrack.youtube(
        videoId: 'video000042',
        title: 'Concert',
        artist: 'Studio',
      )!;
      controller.preferences.resumeSession = true;
      await controller.start([song], 0);
      final frame = TestTransport();
      controller.attachTransport(controller.playbackRequest, frame);
      controller.transportReady(frame);
      controller.transportUpdate(frame, 1, 42100, 180000);
      controller.closeTransport(controller.playbackRequest);
      await box.flush();
      final restored = MusicController(
        storage: box,
        repository: FixtureRepository(),
        playback: FocusBridge(),
      );
      addTearDown(restored.dispose);
      expect(restored.duration, 180000);
      expect(restored.position.value, 42100);
      expect(restored.playing, isFalse);
    },
  );

  test('restore preserves queue, paused offset and styles without replay or history', () async {
    controller.preferences
      ..resumeSession = true
      ..listenHistory = false
      ..lyricsScale = 1.4
      ..centeredLyrics = true
      ..boldLyrics = true
      ..wavySeek = true
      ..remainingTime = false
      ..scrubLyrics = false
      ..windDown = false
      ..wifiSaver = true
      ..meteredSaver = true
      ..pauseOnDisconnect = false
      ..cacheLimit = 32
      ..swipeTracks = false;
    controller.setPlayerStyle(MusicPlayerStyle.cassette);
    final frame = TestTransport();
    await controller.start([
      testVideo('video000011'),
      testVideo('video000012'),
    ], 1);
    controller.attachTransport(controller.playbackRequest, frame);
    controller.transportReady(frame);
    controller.transportUpdate(frame, 1, 18000, 210000);
    controller.setLyricsOffset(750);
    await controller.toggleShuffle();
    await controller.cycleRepeat();
    controller.closeTransport(controller.playbackRequest);
    await box.flush();
    final engine = FocusBridge();
    final restored = MusicController(
      storage: box,
      repository: FixtureRepository(),
      playback: engine,
    );
    addTearDown(restored.dispose);
    expect(restored.current?.id, 'video000012');
    expect(restored.queue.first.id, 'video000011');
    expect(restored.position.value, 18000);
    expect(restored.lyricsOffsetMs, 750);
    expect(restored.preferences.lyricsScale, 1.4);
    expect(restored.preferences.centeredLyrics, isTrue);
    expect(restored.preferences.boldLyrics, isTrue);
    expect(restored.preferences.wavySeek, isTrue);
    expect(restored.preferences.remainingTime, isFalse);
    expect(restored.preferences.scrubLyrics, isFalse);
    expect(restored.preferences.windDown, isFalse);
    expect(restored.preferences.wifiSaver, isTrue);
    expect(restored.preferences.meteredSaver, isTrue);
    expect(restored.preferences.pauseOnDisconnect, isFalse);
    expect(restored.preferences.cacheLimit, 32);
    expect(restored.preferences.swipeTracks, isFalse);
    expect(restored.playerStyle, MusicPlayerStyle.cassette);
    expect(restored.shuffle, isTrue);
    expect(restored.repeat, 1);
    expect(restored.playing, isFalse);
    expect(restored.needsPlayerPresentation, isFalse);
    expect(restored.history, isEmpty);
    expect(restored.playCounts, isEmpty);
    expect(engine.commands, isEmpty);
    await restored.toggle();
    expect(restored.needsPlayerPresentation, isTrue);
  });

  test(
    'only the current transport receives the latest seek during startup',
    () async {
      final first = TestTransport();
      final second = TestTransport();
      await controller.start([
        testVideo('video000007'),
        testVideo('video000008'),
      ], 0);
      controller.attachTransport(controller.playbackRequest, first);
      await controller.seek(10000);
      await controller.next();
      controller.attachTransport(controller.playbackRequest, second);
      controller.transportReady(first);
      expect(first.calls, ['close']);
      expect(controller.position.value, 0);
      await controller.seek(20000);
      await controller.seek(35000);
      expect(controller.position.value, 35000);
      expect(second.calls, isEmpty);
      controller.transportReady(second);
      expect(second.calls, ['seek:35000', 'play']);
      expect(controller.history, isEmpty);
      controller.transportUnavailable(controller.playbackRequest);
      expect(controller.failed, isTrue);
      expect(controller.loading, isFalse);
      expect(second.calls.last, 'close');
    },
  );

  test(
    'reorder, sleep at end and replay keep the current video selected',
    () async {
      final tracks = soundtracks();
      final track = testVideo('video000003');
      await controller.start([tracks.first, track, tracks.last], 1);
      await controller.playNext(tracks.first);
      expect(controller.queue, [track, ...tracks]);
      expect(controller.current, same(track));
      final player = TestTransport();
      controller.attachTransport(controller.playbackRequest, player);
      controller.transportReady(player);
      controller.transportUpdate(player, 1, 4500, 200000);
      controller.setSleepTimerEndOfTrack();
      controller.transportUpdate(player, 0, 200000, 200000);
      expect(controller.sleepTimer.value.active, isFalse);
      expect(controller.playing, isFalse);
      expect(controller.current, same(track));
      expect(
        playback.commands.map((c) => c.$1),
        everyElement(isIn(['acquireFocus', 'releaseFocus'])),
      );
      await controller.toggle();
      expect(controller.needsPlayerPresentation, isFalse);
      expect(controller.position.value, 0);
      expect(controller.current, same(track));
    },
  );

  test('editing duplicate playlist entries persists order without changing the active queue', () async {
    final songs = soundtracks();
    await controller.start(songs, 0);
    controller.createPlaylist('Mix', [songs.first, songs.last, songs.first]);
    controller.reorderPlaylist('Mix', 0, 2);
    controller.removePlaylistTrack('Mix', 1);
    expect(controller.queue, songs);
    await box.flush();
    final reopened = MusicController(
      storage: box,
      playback: FocusBridge(),
      repository: FixtureRepository(),
    );
    addTearDown(reopened.dispose);
    expect(reopened.playlists['Mix']?.map((t) => t.id), [
      'soundtrackB',
      'soundtrackA',
    ]);
  });

  test(
    'playlist rename cannot silently overwrite another collection',
    () async {
      final tracks = soundtracks();
      controller.createPlaylist('Morning', [tracks.first]);
      controller.createPlaylist('Evening', [tracks.last]);
      controller.renamePlaylist('Morning', ' Evening ');
      controller.renamePlaylist('Morning', ' Morning ');
      expect(controller.playlists['Morning']?.single.id, tracks.first.id);
      expect(controller.playlists['Evening']?.single.id, tracks.last.id);
    },
  );

  test(
    'repeated queue entries stay distinct through reorder and removal',
    () async {
      final song = testVideo('video000024');
      final other = testVideo('video000025');
      await controller.start([song, other, song], 2);
      final selected = controller.current;
      expect(selected, isNot(same(song)));
      await controller.reorderQueue(2, 0);
      expect(controller.index, 0);
      await controller.remove(1);
      expect(controller.current, same(selected));
      expect(controller.queue.map((t) => t.id), [song.id, other.id]);
      await controller.stop();
    },
  );

  test(
    'autoplay respects repeat, duplicate results, explicit clearing and resume',
    () async {
      final seed = testVideo('video000021');
      final next = testVideo('video000022');
      final frame = TestTransport();
      await controller.start([seed], 0);
      controller.attachTransport(controller.playbackRequest, frame);
      controller.transportReady(frame);
      controller.relatedNotifier.value = [seed, next, testVideo(next.id)];
      await controller.cycleRepeat();
      controller.transportUpdate(frame, 1, 2000, 210000);
      expect(controller.queue, [seed]);
      await controller.cycleRepeat();
      await controller.cycleRepeat();
      expect(controller.queue, [seed, next]);
      await controller.clearUpNext();
      controller.transportUpdate(frame, 2, 3000, 210000);
      controller.transportUpdate(frame, 1, 4000, 210000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.playing, isTrue);
      expect(controller.queue, [seed]);
      controller.setAutoplay(false);
      controller.setAutoplay(true);
      expect(controller.queue, [seed, next]);
      expect(
        playback.commands.map((c) => c.$1),
        everyElement(isIn(['acquireFocus', 'releaseFocus'])),
      );
    },
  );

  test('sleep fade can be disabled mid-song, extended and cancelled without pausing', () async {
    final frame = TestTransport();
    await controller.start([testVideo('video000031')], 0);
    controller.attachTransport(controller.playbackRequest, frame);
    controller.transportReady(frame);
    controller.setSleepTimerEndOfTrack();
    controller.transportUpdate(frame, 1, 204000, 210000);
    expect(controller.sleepTimer.value.windDownFactor, closeTo(.5, .001));
    expect(double.parse(frame.calls.last.split(':').last), closeTo(.5, .001));
    controller.preferences.windDown = false;
    expect(frame.calls.last, 'volume:1.0');
    controller.transportUpdate(frame, 1, 208000, 210000);
    expect(controller.sleepTimer.value.windDownFactor, 0);
    controller.setSleepTimer(const Duration(minutes: 10));
    controller.extendSleepTimer();
    expect(controller.sleepTimer.value.remaining, const Duration(minutes: 15));
    controller.cancelSleepTimer();
    expect(controller.playing, isTrue);
    expect(frame.calls, isNot(contains('pause')));
  });

  test('daily mixes need six distinct tracks and retain favourites without duplicate songs', () {
    final songs = [
      for (var n = 0; n < 8; n++)
        testVideo('video00000$n', title: 'Session $n', artist: 'Studio $n'),
    ];
    List<MusicAlbum> mixes(int count) => DailyMixes.build(
      history: songs.take(count).toList(),
      favorites: [songs.first, songs.last],
      playCounts: {for (final song in songs) song.id: 2},
      day: DateTime(2026, 1, 1),
      indonesian: true,
    );
    expect(mixes(4), isEmpty);
    final lists = mixes(7);
    expect(lists.map((a) => a.title), ['Mix harian', 'Sering diputar']);
    expect(lists.first.tracks, unorderedEquals(songs));
    expect(lists.first.tracks, mixes(7).first.tracks);
    expect(lists.last.tracks, isNot(contains(songs.last)));
  });

  testWidgets(
    'open a public YouTube playlist in playlist order without private lists',
    (tester) async {
      final storage = await Hive.openBox(
        'playlist_widget',
        bytes: Uint8List(0),
      );
      final music = MusicController(
        storage: storage,
        playback: FocusBridge(),
        repository: youtubeRepository(),
      );
      addTearDown(() async {
        music.dispose();
        await storage.close();
      });
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: MusicPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Anime radio'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .first,
      );
      expect(find.text('Private list'), findsNothing);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anime radio'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Play all'));
      await tester.tap(find.text('Play all'));
      await tester.pumpAndSettle();
      expect(music.queue.map((t) => t.id), ['soundtrackB', 'soundtrackA']);
      expect(music.current?.id, 'soundtrackB');
      expect(music.needsPlayerPresentation, isTrue);
      await tester.ensureVisible(find.text('Shuffle'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Shuffle'));
      await tester.pumpAndSettle();
      expect(music.shuffle, isTrue);
      expect(music.queue.map((t) => t.id), ['soundtrackB', 'soundtrackA']);
      await music.stop();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  Future<MusicController> widgetMusic({
    MusicRepository? repository,
    MusicPlayback? bridge,
  }) async {
    final storage = await Hive.openBox(
      'video_widget_library',
      bytes: Uint8List(0),
    );
    final music = MusicController(
      storage: storage,
      playback: bridge ?? FocusBridge(),
      repository: repository ?? FixtureRepository(),
    );
    addTearDown(() async {
      music.dispose();
      await storage.close();
    });
    return music;
  }

  testWidgets(
    'scrub previews synced words locally; queue drag, save and timer stay usable',
    (tester) async {
      final music = await widgetMusic(
        repository: FixtureRepository(
          cues: const [
            LyricsLine(timeMs: 0, text: 'First verse'),
            LyricsLine(timeMs: 60000, text: 'Second verse'),
          ],
        ),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await music.start(soundtracks(), 0);
      TestTransport.playing(music);
      music.closeTransport(music.playbackRequest);
      await music.refreshLyrics();
      music.preferences
        ..dynamicColors = false
        ..wavySeek = true
        ..remainingTime = false;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: MaterialApp(
            theme: AppTheme.build(AppColors.light),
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
      await tester.pumpAndSettle();
      expect(find.text('3:12'), findsOneWidget);
      await tester.ensureVisible(find.byType(Slider));
      await tester.pumpAndSettle();
      final slider = tester.getCenter(find.byType(Slider));
      final gesture = await tester.startGesture(slider);
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(find.text('Second verse'), findsOneWidget);
      expect(music.position.value, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(music.position.value, greaterThan(0));
      expect(find.text('Second verse'), findsOneWidget);
      await tester.ensureVisible(find.byTooltip('Sleep timer'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Sleep timer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('30 min'));
      await tester.pumpAndSettle();
      expect(music.sleepTimer.value.remaining.inMinutes, 30);
      music.cancelSleepTimer();
      await tester.tap(find.byTooltip('Up Next (2)'));
      await tester.pumpAndSettle();
      final handle = find.byType(ReorderableDragStartListener);
      final target = tester.getCenter(handle.first) + const Offset(0, 8);
      final reorder = await tester.startGesture(tester.getCenter(handle.last));
      await reorder.moveBy(const Offset(0, -24));
      await tester.pump();
      await reorder.moveTo(target);
      await tester.pump(const Duration(milliseconds: 300));
      await reorder.up();
      await tester.pumpAndSettle();
      expect(music.queue.map((track) => track.id), [
        'soundtrackB',
        'soundtrackA',
      ]);
      expect(music.current?.id, 'soundtrackA');
      await tester.tap(find.byTooltip('Save queue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Road trip');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await music.remove(0);
      expect(music.playlists['Road trip']?.map((track) => track.id), [
        'soundtrackB',
        'soundtrackA',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'missing configuration keeps local collections accessible and sends no requests',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 932);
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
      tester.view.viewPadding = tester.view.padding;
      addTearDown(tester.view.reset);
      final music = await widgetMusic(
        repository: FixtureRepository(
          dataApi: YouTubeDataApiClient(
            apiKey: '',
            client: MockClient((request) async {
              requests.add(request.url);
              return http.Response('', 403);
            }),
          ),
        ),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(
              body: MusicPage(),
              bottomNavigationBar: MusicMiniPlayer(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('YouTube is not available in this version of Nova.'),
        findsOneWidget,
      );
      expect(find.byTooltip('Music settings'), findsOneWidget);
      expect(find.text('New playlist'), findsOneWidget);
      await captureNova(tester, '07-music-empty');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(requests, isEmpty);
      expect(music.current, isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('a pending chart cannot block local playlists or change tabs', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 710);
    addTearDown(tester.view.reset);
    await tester.runAsync(loadNovaFonts);
    final storage = await Hive.openBox('pending_chart', bytes: Uint8List(0));
    final chart = Completer<http.Response>();
    final music = MusicController(
      storage: storage,
      playback: FocusBridge(),
      repository: FixtureRepository(
        dataApi: YouTubeDataApiClient(
          apiKey: 'test_key',
          client: MockClient((request) async {
            requests.add(request.url);
            return chart.future;
          }),
        ),
      ),
    );
    addTearDown(() async {
      music.dispose();
      await storage.close();
    });
    const playlist = 'Musik untuk perjalanan pulang di malam hari';
    music.createPlaylist(playlist, [soundtracks().first]);
    final colors = AppColors.create(
      brightness: Brightness.light,
      accent: const Color(0xff007f76),
    );
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: music,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(colors, fontFamily: 'NotoSans'),
          locale: const Locale('id'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(1.6),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const Scaffold(body: MusicPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(KumaShimmer), findsOneWidget);
    expect(requests.single.pathSegments.last, 'videos');
    await captureNova(tester, '07-music-loading-id');
    expect(find.text('Koleksimu'), findsOneWidget);
    await tester.ensureVisible(find.text('Playlist').last);
    await tester.tap(find.text('Playlist').last);
    await tester.pumpAndSettle();
    expect(find.text('Playlist baru'), findsOneWidget);
    chart.complete(http.Response('Access denied', 403));
    await tester.pumpAndSettle();
    expect(find.text('Coba lagi'), findsNothing);
    expect(find.text(playlist), findsOneWidget);
    await tester.tap(find.text(playlist));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Soundtrack A'));
    await tester.tap(find.text('Soundtrack A'));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'soundtrackA');
    expect(music.needsPlayerPresentation, isTrue);
    expect(requests, hasLength(1));
    await music.stop();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('Music failures are localized without provider diagnostics', () async {
    for (final code in ['en', 'id']) {
      final loc = await AppLocalizations.delegate.load(Locale(code));
      String message(YouTubeApiErrorKind kind) =>
          musicErrorMessage(loc, YouTubeApiException(kind, statusCode: 403));
      expect(message(YouTubeApiErrorKind.quotaExceeded), loc.musicApiQuota);
      expect(message(YouTubeApiErrorKind.timeout), loc.musicApiTimeout);
      expect(message(YouTubeApiErrorKind.network), loc.musicListError);
      expect(
        message(YouTubeApiErrorKind.restricted),
        contains(code == 'id' ? 'memverifikasi Nova' : 'verify Nova'),
      );
      expect(
        message(YouTubeApiErrorKind.accessDenied),
        isNot(message(YouTubeApiErrorKind.restricted)),
      );
      final diagnostics = RegExp(
        r'\b(api|key|403|exception|kunci|project)\b',
        caseSensitive: false,
      );
      for (final kind in YouTubeApiErrorKind.values) {
        expect(message(kind), isNot(matches(diagnostics)));
      }
      expect(
        musicErrorMessage(loc, StateError('sensitive')),
        loc.musicListError,
      );
    }
  });

  testWidgets(
    'YouTube access failure leaves the library, artist and search usable',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.runAsync(loadNovaFonts);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final storage = await Hive.openBox('music_denied', bytes: Uint8List(0));
      var chartAvailable = false;
      final music = MusicController(
        storage: storage,
        playback: FocusBridge(),
        repository: FixtureRepository(
          dataApi: YouTubeDataApiClient(
            apiKey: 'test_key',
            client: MockClient((request) async {
              requests.add(request.url);
              if (chartAvailable && request.url.path.endsWith('/videos')) {
                return http.Response(
                  jsonEncode({
                    'items': [
                      {
                        'id': 'soundtrackA',
                        'snippet': {
                          'title': 'Better in Blue',
                          'channelTitle': 'Kite House',
                          'categoryId': '10',
                          'thumbnails': {
                            'high': {
                              'url': 'https://library.invalid/fantasy.webp',
                            },
                          },
                        },
                        'contentDetails': {'duration': 'PT3M12S'},
                        'status': {
                          'privacyStatus': 'public',
                          'embeddable': true,
                        },
                      },
                    ],
                  }),
                  200,
                );
              }
              return http.Response(
                jsonEncode({
                  'error': {
                    'message': 'secret-project',
                    'details': [
                      {'reason': 'API_KEY_ANDROID_APP_BLOCKED'},
                    ],
                  },
                }),
                403,
              );
            }),
          ),
        ),
      );
      addTearDown(() async {
        music.dispose();
        await storage.close();
      });
      music.preferences.dynamicColors = false;
      final app = ChangeNotifierProvider.value(
        value: music,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.build(appTheme, fontFamily: 'NotoSans'),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) =>
              NovaEventScope(now: () => DateTime.utc(2027, 1, 1), child: child!),
          home: const Scaffold(
            body: MusicPage(),
            bottomNavigationBar: MusicMiniPlayer(),
          ),
        ),
      );
      await tester.pumpWidget(app);
      await tester.pumpAndSettle();
      expect(find.textContaining('verify Nova'), findsOneWidget);
      expect(find.text('New playlist'), findsOneWidget);
      await captureNova(tester, '07-music-denied-empty');
      final songs = <MusicTrack>[];
      // Prime the same image providers as FluentPoster with local test art.
      for (final (id, title, artist) in [
        ('galaxy', 'After Midnight', 'Orbit Lane'),
        ('fantasy', 'Paper Lanterns', 'Mira June'),
        ('neon', 'Night Train', 'City Signals'),
        ('anime', 'Blue Horizon', 'Summer Club'),
      ]) {
        final art = 'https://library.invalid/$id.webp';
        final track = MusicTrack.youtube(
          videoId: id.padRight(11, '0'),
          title: title,
          artist: artist,
          art: art,
          seconds: 192,
        )!;
        songs.add(track);
        final keys = <Object>[];
        await tester.runAsync(() async {
          final bytes = File('assets/decorations/banners/$id.webp')
              .readAsBytesSync();
          final image = await decodeImageFromList(bytes);
          for (final size in [32, 64, 96, 128, 160, 224]) {
            final key = await ResizeImage.resizeIfNeeded(
              size,
              null,
              CachedNetworkImageProvider(art),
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
        });
        addTearDown(() {
          for (final key in keys) {
            imageCache.evict(key);
          }
        });
        await music.start([track], 0);
        TestTransport.playing(music, position: 42000);
        music.closeTransport(music.playbackRequest);
      }
      music.favorite(songs.first);
      music.createPlaylist('Night rides', songs);
      await tester.pumpAndSettle();
      expect(requests.single.pathSegments.last, 'videos');
      expect(find.textContaining('secret-project'), findsNothing);
      expect(find.textContaining('API_KEY'), findsNothing);
      expect(find.textContaining('verify Nova'), findsOneWidget);
      expect(find.text('Recently played'), findsOneWidget);
      expect(find.text('Continue listening'), findsOneWidget);
      expect(find.byType(MusicMiniPlayer), findsOneWidget);
      expect(find.text('Your library'), findsOneWidget);
      await captureNova(tester, '07-music-denied');
      final discovery = find
          .descendant(
            of: find.byType(MusicPage),
            matching: find.byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            ),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('Favorite artists'),
        220,
        scrollable: discovery,
        maxScrolls: 8,
      );
      expect(find.text('Favorite artists'), findsOneWidget);
      await tester.pumpAndSettle();
      final artist = find.descendant(
        of: find.ancestor(
          of: find.text('Favorite artists'),
          matching: find.byType(AppRail),
        ),
        matching: find.text('Orbit Lane'),
      );
      await tester.ensureVisible(artist);
      await tester.tap(artist);
      await tester.pumpAndSettle();
      expect(find.byType(MusicArtistPage), findsOneWidget);
      expect(find.text('After Midnight'), findsOneWidget);
      expect(requests.last.host, 'youtube.googleapis.com');
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byTooltip('Music settings'),
        -220,
        scrollable: discovery,
        maxScrolls: 8,
      );
      await tester.pumpAndSettle();
      chartAvailable = true;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Better in Blue'), findsOneWidget);
      expect(find.textContaining('verify Nova'), findsNothing);
      await captureNova(tester, '07-music');
      for (final width in [320.0, 360.0, 412.0, 430.0, 768.0]) {
        tester.view.physicalSize = Size(width, 852);
        await tester.pumpAndSettle();
        final title = tester.getRect(find.text('Better in Blue'));
        expect(find.byType(SeasonalBannerDecoration), findsNothing);
        expect(title.left, greaterThanOrEqualTo(0));
        expect(title.right, lessThanOrEqualTo(width));
        expect(
          tester.getSize(find.byTooltip('Music settings')).shortestSide,
          greaterThanOrEqualTo(48),
        );
      }
      tester.view.physicalSize = const Size(393, 852);
      await tester.pumpAndSettle();
      chartAvailable = false;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(find.text('Better in Blue'), findsOneWidget);
      expect(find.textContaining('verify Nova'), findsOneWidget);
      final playlist = find.text('Night rides');
      await tester.scrollUntilVisible(
        playlist,
        220,
        scrollable: discovery,
        maxScrolls: 8,
      );
      await tester.pumpAndSettle();
      await tester.tap(playlist);
      await tester.pumpAndSettle();
      expect(find.byType(MusicCollectionPage), findsOneWidget);
      expect(find.text('Add songs'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('History').last);
      await tester.tap(find.text('History').last);
      await tester.pumpAndSettle();
      expect(find.text('Clear history'), findsOneWidget);
      expect(find.text('Paper Lanterns'), findsOneWidget);
      expect(
        requests.where(
          (request) => request.queryParameters['chart'] == 'mostPopular',
        ),
        hasLength(3),
      );
      await tester.scrollUntilVisible(
        find.byType(TextField),
        -220,
        scrollable: discovery,
        maxScrolls: 8,
      );
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextField), 'night');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(requests.last.pathSegments.last, 'search');
      expect(requests.last.queryParameters['q'], 'night');
      expect(
        requests.map((uri) => uri.host),
        everyElement('youtube.googleapis.com'),
      );
      expect(find.text('Night rides'), findsOneWidget);
      expect(find.text('Night Train'), findsOneWidget);
      expect(find.text('Paper Lanterns'), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Night Train'));
      await tester.tap(find.text('Night Train'));
      await tester.pump();
      music.transportUnavailable(music.playbackRequest);
      await tester.pumpAndSettle();
      expect(music.current?.id, songs[2].id);
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Night rides'));
      await tester.tap(find.text('Night rides'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add songs'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Paper');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(find.textContaining('verify Nova'), findsOneWidget);
      expect(find.text('Paper Lanterns'), findsOneWidget);
      await tester.tap(find.byTooltip('Remove from playlist'));
      await tester.pumpAndSettle();
      expect(music.playlists['Night rides']!.map((track) => track.id), [
        songs[0].id,
        songs[2].id,
        songs[3].id,
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('playlist edits preserve duplicate occurrences and empty lists', (
    tester,
  ) async {
    final music = await widgetMusic();
    final tracks = soundtracks();
    music.createPlaylist('Commute', [tracks.first, tracks.last, tracks.first]);
    music.createPlaylist('Saved');
    music.favorite(tracks.last);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: music,
        child: MaterialApp(
          theme: AppTheme.build(AppColors.light),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MusicCollectionPage(
            localPlaylistName: 'Commute',
            initialTitle: 'Commute',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Rename playlist'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' Saved ');
    await tester.pumpAndSettle();
    expect(
      find.text('A playlist with that name already exists.'),
      findsOneWidget,
    );
    await tester.enterText(find.byType(TextField), 'Weekend');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(music.playlists.containsKey('Commute'), isFalse);
    await tester.tap(find.byTooltip('Edit'));
    await tester.pumpAndSettle();
    final remove = find.byTooltip('Remove from playlist');
    await tester.tap(remove.first);
    await tester.pumpAndSettle();
    expect(music.playlists['Weekend']?.map((t) => t.id), [
      'soundtrackB',
      'soundtrackA',
    ]);
    await tester.tap(find.byTooltip('Move song').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();
    expect(music.playlists['Weekend']?.map((t) => t.id), [
      'soundtrackA',
      'soundtrackB',
    ]);
    for (var i = 0; i < 2; i++) {
      await tester.tap(remove.first);
      await tester.pumpAndSettle();
    }
    expect(music.playlists['Weekend'], isEmpty);
    await tester.tap(find.text('Add songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Add to playlist'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(music.playlists['Weekend']?.single.id, 'soundtrackB');
    expect(find.text('Soundtrack B'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('paused video appears in Continue Listening', (tester) async {
    final music = await widgetMusic();
    final tracks = soundtracks();
    await music.start(tracks, 0);
    TestTransport.playing(music, position: 42000);
    await music.pause();
    music.closeTransport(music.playbackRequest);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: music,
        child: MaterialApp(
          theme: AppTheme.build(appTheme),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: MusicPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Continue listening'), findsOneWidget);
    expect(find.text('0:42 / 3:12'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'manual search is debounced and selecting a result waits for confirmation',
    (tester) async {
      final music = await widgetMusic(repository: youtubeRepository());
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: MusicPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final field = find.byType(TextField);
      await tester.enterText(field, 'Sou');
      await tester.pump(const Duration(milliseconds: 60));
      await tester.enterText(field, 'Soundtrack');
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(
        requests
            .where((u) => u.path.endsWith('/search'))
            .map((u) => u.queryParameters['q']),
        ['Soundtrack'],
      );
      await tester.ensureVisible(find.text('Soundtrack A').last);
      await tester.tap(find.text('Soundtrack A').last);
      await tester.pumpAndSettle();
      expect(music.current?.id, 'soundtrackA');
      expect(music.playing, isFalse);
      expect(music.history, isEmpty);
      TestTransport.playing(music);
      expect(music.playing, isTrue);
      expect(music.history.single.id, 'soundtrackA');
      await music.stop();
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'compact Music settings persist and every layout keeps navigation usable',
    (tester) async {
      final music = await widgetMusic();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: music,
          child: MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(1.5),
              ),
              child: child!,
            ),
            home: const Scaffold(
              body: MusicPage(),
              bottomNavigationBar: MusicMiniPlayer(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Music settings'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Player Appearance'));
      await tester.pumpAndSettle();
      expect(find.byType(MusicArtDesign), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Dynamic colors'),
        160,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Dynamic colors'));
      await tester.pumpAndSettle();
      expect(music.preferences.dynamicColors, isFalse);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await music.start(soundtracks(), 0);
      TestTransport.playing(music, position: 12000);
      music.closeTransport(music.playbackRequest);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(MusicMiniPlayer),
          matching: find.text('Soundtrack A'),
        ),
      );
      await tester.pumpAndSettle();
      for (final style in MusicPlayerStyle.values) {
        music.setPlayerStyle(style);
        await tester.pumpAndSettle();
        expect(find.byType(MusicFullPlayer), findsOneWidget);
        expect(find.byTooltip('Lyrics'), findsOneWidget);
        if (style == MusicPlayerStyle.lyricsFirst) {
          expect(
            find.text('No lyrics available for this track.'),
            findsOneWidget,
          );
        } else {
          expect(find.byType(Slider), findsOneWidget);
        }
        expect(tester.takeException(), isNull);
      }
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(music.current?.id, 'soundtrackA');
      expect(music.position.value, 12000);
      expect(music.playing, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('Lyrics First appearance preview follows the active lyric', (
    tester,
  ) async {
    final music = await widgetMusic(
      repository: FixtureRepository(
        cues: const [
          LyricsLine(timeMs: 0, text: 'First preview verse'),
          LyricsLine(timeMs: 60000, text: 'Second preview verse'),
        ],
      ),
    );
    await music.start(soundtracks(), 0);
    TestTransport.playing(music);
    music.closeTransport(music.playbackRequest);
    await music.refreshLyrics();
    music.preferences
      ..dynamicColors = false
      ..animatedBackground = false
      ..artworkMotion = 0;
    music.setPlayerStyle(MusicPlayerStyle.lyricsFirst);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: music,
        child: MaterialApp(
          theme: AppTheme.build(appTheme),
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: MusicPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Music settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Player Appearance'));
    await tester.pumpAndSettle();
    expect(find.text('First preview verse'), findsOneWidget);
    await music.seek(65000);
    await tester.pumpAndSettle();
    expect(find.text('Second preview verse'), findsOneWidget);
    expect(find.text('First preview verse'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'leaving the foreground closes a remote session and never auto-plays on return',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final storage = await Hive.openBox(
        'music_background',
        bytes: Uint8List(0),
      );
      final engine = FocusBridge();
      final music = MusicController(
        storage: storage,
        playback: engine,
        repository: FixtureRepository(),
      );
      addTearDown(() async {
        music.dispose();
        await storage.close();
      });
      await music.start(soundtracks(), 0);
      final frame = TestTransport.playing(music, position: 45000);
      expect(music.playing, isTrue);
      final request = music.playbackRequest;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      expect(music.playing, isFalse);
      expect(frame.calls.last, 'close');
      expect(engine.commands.last.$1, 'releaseFocus');
      expect((engine.commands.last.$2 as Map)['request'], request);
      music.transportUpdate(frame, 1, 46000, 192000);
      expect(music.position.value, 45000);
      expect(music.playing, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(music.playing, isFalse);
      expect(music.position.value, 45000);
      expect(music.needsPlayerPresentation, isFalse);
      await music.toggle();
      expect(music.needsPlayerPresentation, isTrue);
      expect(music.attachTransport(request, frame), isFalse);
      await music.stop();
    },
  );

  testWidgets(
    'a slow decoder has time to buffer and retries from its last confirmed position',
    (tester) async {
      final music = await widgetMusic();
      await music.start([testVideo('video000006')], 0);
      final player = TestTransport();
      music.attachTransport(music.playbackRequest, player);
      await tester.pump(const Duration(seconds: 16));
      music.transportReady(player);
      music.transportUpdate(player, 3, 0, 220000);
      await tester.pump(const Duration(seconds: 7));
      music.transportUpdate(player, 1, 9000, 220000);
      expect(music.playing, isTrue);
      expect(music.history.single.id, 'video000006');
      music.transportUpdate(player, 3, 9100, 220000);
      await tester.pump(const Duration(seconds: 12));
      music.transportUpdate(player, 3, 14000, 220000);
      await tester.pump(const Duration(seconds: 10));
      expect(music.failed, isFalse);
      music.transportUpdate(player, 3, 14000, 220000);
      await tester.pump(const Duration(seconds: 11));
      expect(music.failed, isTrue);
      await music.toggle();
      expect(music.position.value, 14000);
      expect(music.duration, 220000);
      expect(music.needsPlayerPresentation, isTrue);
      await music.stop();
    },
  );
  testWidgets(
    'no provider confirmation times out; retry starts a fresh session',
    (tester) async {
      final controller = await widgetMusic();
      await controller.start([testVideo('video000004')], 0);
      final player = TestTransport();
      controller.attachTransport(controller.playbackRequest, player);
      controller.transportReady(player);
      controller.transportUpdate(player, 3, 0, 0);
      await tester.pump(const Duration(seconds: 21));
      expect(controller.failed, isTrue);
      expect(controller.loading, isFalse);
      expect(controller.playing, isFalse);
      expect(controller.history, isEmpty);
      expect(player.calls.last, 'close');
      await controller.toggle();
      expect(controller.failed, isFalse);
      expect(controller.needsPlayerPresentation, isTrue);
      await controller.stop();
    },
  );

  testWidgets(
    'one play opens the selected YouTube song without a picker, video or false history',
    (tester) async {
      final bridge = FocusBridge()..unavailable = true;
      final controller = await widgetMusic(bridge: bridge);
      final track = testVideo('video000005');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(
        track.source,
        Uri.https('www.youtube.com', '/watch', {'v': track.id}),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: controller,
          child: MaterialApp(
            theme: AppTheme.build(appTheme),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: TextScaler.linear(1.5),
              ),
              child: child!,
            ),
            home: const Scaffold(bottomNavigationBar: MusicMiniPlayer()),
          ),
        ),
      );
      expect(find.byTooltip('Stop playback'), findsNothing);
      await controller.start([track], 0);
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      expect(find.text('Watch on YouTube'), findsNothing);
      expect(find.byType(MusicArtDesign), findsOneWidget);
      expect(
        tester.getTopLeft(find.byType(MusicArtDesign)).dy,
        lessThan(tester.getTopLeft(find.text(track.title)).dy),
      );
      final handoffs = bridge.commands.where((cmd) => cmd.$1 == 'openMusic');
      expect(handoffs, isEmpty);
      expect(find.text('Play with…'), findsNothing);
      expect(find.text('Choose audio file'), findsNothing);
      expect(controller.playing, isFalse);
      expect(controller.loading, isFalse);
      expect(controller.history, isEmpty);
      expect(controller.failed, isTrue);
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpAndSettle();
      expect(find.byType(MusicArtDesign), findsOneWidget);
      expect(find.byTooltip('Open YouTube Music'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsNothing);
      expect(controller.current, same(track));
      expect(find.byType(MusicMiniPlayer), findsOneWidget);
      await tester.tap(find.byTooltip('Stop playback'));
      await tester.pumpAndSettle();
      expect(find.text(track.title), findsNothing);
      // The offline palette request must time out without restoring the player.
      await tester.pump(const Duration(seconds: 6));
      expect(find.byType(MusicFullPlayer), findsNothing);
    },
  );

  test('update retains unresolved collections and repairs every occurrence only on explicit replacement', () async {
    final old = {
      'id': 'legacy1',
      'title': 'Old track',
      'artist': 'Archive',
      'path': '/archive/1',
      'seconds': 180,
    };
    final song = testVideo('video000076');
    final mixed = [old, song.toMap()];
    await box.putAll({
      'theme': 7,
      'music.favorites': mixed,
      'music.history': mixed,
      'music.playCounts': {'legacy1': 4, song.id: 2},
      'music.playlists': {
        'Old': [old, old],
        'Night': mixed,
      },
      'music.queue': mixed,
      'music.session': {
        'provider': 'youtube',
        'id': song.id,
        'index': 1,
        'position': 14000,
      },
    });
    MusicController reopen() {
      final music = MusicController(
        storage: box,
        playback: FocusBridge(),
        repository: FixtureRepository(),
      );
      addTearDown(music.dispose);
      return music;
    }

    final restored = reopen();
    expect(restored.current?.id, song.id);
    expect(restored.position.value, 14000);
    expect(restored.index, 0);
    expect(restored.queue.single.id, song.id);
    expect(restored.playlists.keys, unorderedEquals(['Old', 'Night']));
    final unresolved = restored.playlists['Old']!.first;
    expect(unresolved.provider, 'unavailable');
    expect(unresolved.title, 'Old track');
    expect(unresolved.artist, 'Archive');
    expect(restored.history.first.isYouTube, isFalse);
    expect(restored.favorites.first.isYouTube, isFalse);
    await restored.start(restored.playlists['Night']!, 0);
    expect(restored.needsPlayerPresentation, isFalse);
    expect(restored.history, hasLength(2));
    await restored.appendAll([unresolved, song]);
    expect(restored.queue.every((track) => track.isYouTube), isTrue);
    restored.editPlaylist('Night', song, remove: true);
    restored.favorite(song);
    await box.flush();
    final edited = reopen();
    expect(edited.playlists['Night']!.single.title, unresolved.title);
    expect(edited.favorites.single.isYouTube, isFalse);
    final replacement = testVideo('video000077');
    edited.replaceUnavailable(edited.favorites.single, replacement);
    await box.flush();
    final repaired = reopen();
    expect(repaired.playlists['Old']!.map((t) => t.id), [
      replacement.id,
      replacement.id,
    ]);
    expect(repaired.playlists['Night']!.single.id, replacement.id);
    expect(repaired.favorites.single.id, replacement.id);
    expect(repaired.history.map((t) => t.id), [replacement.id, song.id]);
    expect(repaired.playCounts[replacement.id], 4);
    expect(repaired.playCounts[song.id], 2);
    expect(box.get('theme'), 7);
  });

  testWidgets(
    'shelves reserve scaled space for artwork and both caption lines',
    (tester) async {
      final track = soundtracks().first;
      for (final (shelf, caption) in [
        (MusicShelf(title: 'Lagu', tracks: [track]), track.artist),
        (
          const MusicShelf(
            title: 'Album',
            albums: [
              MusicAlbum(
                id: 'album',
                title: 'Album title',
                artist: 'Artist name',
              ),
            ],
          ),
          'Artist name',
        ),
        (
          const MusicShelf(
            title: 'Artis',
            artists: [
              MusicArtist(id: 'artist', name: 'Artist with a long name'),
            ],
          ),
          'Artist with a long name',
        ),
      ]) {
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: controller,
            child: MaterialApp(
              theme: AppTheme.build(appTheme),
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: MediaQuery(
                data: const MediaQueryData(
                  textScaler: TextScaler.linear(2),
                  disableAnimations: true,
                ),
                child: Scaffold(body: MusicShelfRail(shelf: shelf)),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final rail = tester.getRect(find.byType(ListView));
        final label = tester.getRect(find.text(caption));
        expect(label.bottom, lessThanOrEqualTo(rail.bottom));
        expect(label.height, greaterThan(20));
      }
    },
  );

  testWidgets(
    'music stays in sync across capsule tabs, search, player and landscape',
    (tester) async {
      final memBox = await Hive.openBox('widget_library', bytes: Uint8List(0));
      final widgetPlayback = FocusBridge()..unavailable = true;
      final widgetController = MusicController(
        storage: memBox,
        playback: widgetPlayback,
        repository: youtubeRepository(),
      );
      addTearDown(() async {
        widgetController.dispose();
        await memBox.close();
      });
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      widgetController.preferences.dynamicColors = false;
      int tab = 0;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: widgetController,
          child: MaterialApp(
            theme: AppTheme.build(appTheme),
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: StatefulBuilder(
              builder: (context, update) => Scaffold(
                body: TabStage(
                  index: tab,
                  children: const [
                    MusicPage(),
                    Center(child: Text('Library tab')),
                  ],
                ),
                bottomNavigationBar: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const MusicMiniPlayer(),
                    AndroidNavBar(
                      index: tab,
                      onSelect: (i) => update(() => tab = i),
                      items: const [
                        AndroidNavItem(icon: Icons.music_note, label: 'Music'),
                        AndroidNavItem(icon: Icons.bookmark, label: 'Library'),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests.map((r) => r.pathSegments.last), ['videos', 'playlists']);
      expect(requests.first.queryParameters['regionCode'], 'ID');
      expect(find.text('Trending in Indonesia'), findsOneWidget);
      for (final (label, query) in [
        ('Anime OST', 'anime ost'),
        ('Opening', 'anime opening'),
        ('Ending', 'anime ending'),
      ]) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(
          requests
              .lastWhere((r) => r.path.endsWith('/search'))
              .queryParameters['q'],
          query,
        );
      }
      await tester.enterText(find.byType(TextField), 'Nova Live');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(
        requests
            .lastWhere((r) => r.path.endsWith('/search'))
            .queryParameters['q'],
        'Nova Live',
      );
      await tester.ensureVisible(find.text('Soundtrack B'));
      await tester.tap(find.text('Soundtrack B'));
      await tester.pumpAndSettle();
      expect(widgetController.current?.id, 'soundtrackB');
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      expect(find.byType(MusicArtDesign), findsOneWidget);
      expect(widgetController.playing, isFalse);
      expect(widgetController.history, isEmpty);
      expect(
        widgetPlayback.commands.where((c) => c.$1 == 'openMusic'),
        isEmpty,
      );
      expect(find.text('Choose audio file'), findsNothing);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Library'));
      await tester.pumpAndSettle();
      expect(find.text('Library tab'), findsOneWidget);
      expect(find.text('Soundtrack B'), findsOneWidget);
      await tester.tap(find.text('Soundtrack B'));
      await tester.pumpAndSettle();
      expect(find.byType(MusicFullPlayer), findsOneWidget);
      expect(find.text('Soundtrack B'), findsAtLeastNWidgets(1));
      tester.view.physicalSize = const Size(812, 375);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.ensureVisible(find.byTooltip('Add to favorites'));
      await tester.tap(find.byTooltip('Add to favorites'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(widgetController.favorites.single.id, 'soundtrackB');
      expect(find.byTooltip('Remove from favorites'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Nova Live'), findsOneWidget);
    },
  );
}
