import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/ui/pages/music/musicDetailPages.dart';
import 'package:kumaanime/ui/pages/music/musicErrors.dart';
import 'package:kumaanime/core/music/musicController.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/music/providers/youtube_data_api.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/features/music/player/music_art_design.dart';
import 'package:kumaanime/ui/pages/music/youtubePlayer.dart';
import 'package:kumaanime/features/music/services/daily_mixes.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/models/widgets/tabStage.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:kumaanime/ui/pages/music/musicPlayer.dart';
import 'package:kumaanime/ui/pages/music/musicFullPlayer.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:provider/provider.dart';

import 'nova_capture.dart';

Map<String, Object> _track(String id) => {
  'id': id,
  'title': 'Soundtrack $id',
  'user': {'name': 'Studio $id'},
  'duration': 192,
  'permalink': '/studio/$id',
  'access': {'stream': true},
  'is_stream_gated': false,
  'is_streamable': true,
};

class _Playback implements MusicPlayback {
  final updates = StreamController<Map>.broadcast(sync: true);
  final nativeTracks = <String>[];
  final commands = <(String, Object?)>[];
  int? request;
  @override
  Stream<Map> get events => updates.stream;
  @override
  Future<void> send(String command, [Object? arg]) async {
    commands.add((command, arg));
    if (command == 'setQueue') {
      final queue = arg as Map;
      final index = queue['index'] as int;
      request = queue['request'] as int;
      for (final track in queue['tracks'] as List) {
        nativeTracks.add(track['id'] as String);
      }
      publish(
        queue['tracks'][index]['id'],
        index,
        shuffle: queue['shuffle'] == true,
        playing: queue['paused'] != true,
        position: queue['position'] as int? ?? 0,
      );
    } else if (command == 'append' || command == 'insertAt') {
      final media = command == 'append' ? arg : (arg as Map)['track'];
      nativeTracks.add((media as Map)['id'] as String);
    }
  }

  void publish(
    String id,
    int index, {
    bool playing = true,
    int position = 0,
    int repeat = 0,
    bool shuffle = false,
    bool ended = false,
    int? session,
  }) {
    updates.add({
      'request': session ?? request,
      'ended': ended,
      'id': id,
      'index': index,
      'playing': playing,
      'loading': false,
      'duration': 192000,
      'position': position,
      'shuffle': shuffle,
      'repeat': repeat,
    });
  }

  @override
  void dispose() => updates.close();
}

class _AndroidPlayback extends _Playback implements AndroidMusicPlayback {}

class _Video implements YouTubePlayback, MusicRatePlayback {
  final calls = <String>[];
  Completer<void>? closing;

  @override
  Future<void> close() async {
    calls.add('close');
    await closing?.future;
  }

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> seek(int milliseconds) async => calls.add('seek:$milliseconds');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');
  @override
  Future<void> setRate(double rate) async => calls.add('speed:$rate');
}

MusicTrack _video(String id) => MusicTrack.youtube(
  videoId: id,
  title: 'Video $id',
  artist: 'Artist',
  seconds: 210,
)!;

void main() {
  late Directory dir;
  late Box box;
  late MusicController controller;
  late _Playback playback;
  final requests = <Uri>[];

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('nova-music');
    Hive.init(dir.path);
    box = await Hive.openBox('library');
    requests.clear();
    playback = _Playback();
    final catalog = MusicCatalog(
      client: MockClient((request) async {
        requests.add(request.url);
        return http.Response(
          jsonEncode({
            'data': [
              _track('A'),
              _track('A'),
              _track('B'),
              {..._track('C'), 'is_stream_gated': true},
              {
                ..._track('D'),
                'access': {'stream': false},
              },
              {..._track('E'), 'is_streamable': false},
              {..._track('F'), 'is_unlisted': true},
              {..._track('G'), 'is_delete': true},
              _track('../invalid'),
            ],
          }),
          200,
        );
      }),
    );
    controller = MusicController(
      storage: box,
      playback: playback,
      catalog: catalog,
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
        playback: _Playback(),
        catalog: controller.catalog,
      );
      addTearDown(legacy.dispose);
      expect(MusicPlayerStyle.values.length, 7);
      expect(legacy.playerStyle, MusicPlayerStyle.classic);
      expect(legacy.preferences.fullBleed, isTrue);
    },
  );

  MusicRepository youtubeRepository() => MusicRepository(
    audiusCatalog: controller.catalog,
    dataApi: YouTubeDataApiClient(
      apiKey: 'test-only',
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
            for (final id in ['A', 'B'])
              {
                'id': {'videoId': 'soundtrack$id'},
              },
          ],
          'playlists' => [
            for (final private in [true, false])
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
            for (final id in ['B', 'A'])
              {
                'contentDetails': {'videoId': 'soundtrack$id'},
              },
          ],
          _ => fail('Unexpected YouTube resource: ${uri.path}'),
        };
        return http.Response(jsonEncode({'items': items}), 200);
      }),
    ),
  );

  test(
    'public-only catalog deduplicates, encodes queries and coalesces requests',
    () async {
      final tracks = (await Future.wait([
        controller.catalog.load(' OST & rock '),
        controller.catalog.load('ost & rock'),
      ])).first;
      expect(tracks.map((t) => t.id), ['A', 'B']);
      expect(requests.single.queryParameters['query'], 'ost & rock');
      expect(tracks.first.source.host, 'audius.co');
      expect(
        tracks.first.url,
        'https://api.audius.co/v1/tracks/A/stream?app_name=Nova',
      );
      await controller.catalog.load('ost & rock');
      expect(requests, hasLength(1));
    },
  );

  test('notification updates follow track identity, not stale queue offsets; stopped audio cannot revive', () async {
    final tracks = await controller.catalog.load('');
    await controller.start(tracks, 1);
    await controller.remove(0);
    playback.publish('B', 1, position: 50000, repeat: 2, shuffle: true);
    expect(controller.current?.id, 'B');
    expect(controller.index, 0);
    expect(controller.position.value, 50000);
    expect(controller.repeat, 2);
    expect(controller.shuffle, isTrue);
    await controller.append(tracks.first);
    await controller.append(tracks.first);
    expect(controller.queue.map((t) => t.id), ['B', 'A']);
    playback.publish('A', 1, playing: false);
    expect(controller.history.map((t) => t.id), ['B']);
    playback.publish('A', 1);
    expect(controller.history.map((t) => t.id), ['A', 'B']);
    await controller.stop();
    playback.publish('B', 0);
    expect(controller.current, isNull);
  });

  test(
    'a call blocks late native music and resumes only without an explicit seek',
    () async {
      final sessions = AudioSessionManager.instance;
      await controller.playCollection(await controller.catalog.load(''));
      playback.publish('A', 0, position: 12000);
      final call = (await sessions.acquire(AudioUse.call))!;
      addTearDown(call.release);
      expect(controller.playing, isFalse);
      playback.publish('A', 0, position: 12400);
      expect(playback.commands.last.$1, 'pause');
      await call.release();
      expect(playback.commands.last.$1, 'play');
      playback.publish('A', 0, position: 13000);
      final note = (await sessions.acquire(
        AudioUse.voiceNote,
        onInterrupt: () async {},
      ))!;
      addTearDown(note.release);
      await controller.seek(16000);
      await note.release();
      expect(controller.position.value, 16000);
      expect(controller.playing, isFalse);
      expect(
        playback.commands.where((command) => command.$1 == 'play'),
        hasLength(1),
      );
    },
  );

  test('watch handoff resumes only the interrupted audio, never a manually paused session', () async {
    final focus = MediaAudioCoordinator.instance;
    Future<void> watch() async {}
    focus.registerVideoPauser(watch);
    addTearDown(() => focus.unregisterVideoPauser(watch));
    await controller.playCollection(await controller.catalog.load(''));
    playback.publish('A', 0, position: 23000);
    expect(await focus.claimForPlayback(watch), isTrue);
    expect(controller.playing, isFalse);
    expect(playback.commands.last.$1, 'pause');
    await focus.finishPlayback(watch);
    expect(playback.commands.last.$1, 'play');
    expect(controller.position.value, 23000);
    playback.publish('A', 0, position: 24000);
    await focus.claimForPlayback(watch);
    await controller.pause();
    await focus.finishPlayback(watch);
    expect(playback.commands.where((c) => c.$1 == 'play'), hasLength(1));
    expect(controller.playing, isFalse);
    expect(controller.playCounts['A'], 1);
  });

  test('a hidden YouTube session is never resumed by Watch', () async {
    final focus = MediaAudioCoordinator.instance;
    Future<void> watch() async {}
    focus.registerVideoPauser(watch);
    addTearDown(() => focus.unregisterVideoPauser(watch));
    final frame = _Video();
    await controller.start([_video('video000082')], 0);
    controller.attachVideo(controller.videoRequest, frame);
    controller.videoReady(frame);
    controller.videoUpdate(frame, 1, 12300, 210000);
    await focus.claimForPlayback(watch);
    controller.hideVideo(controller.videoRequest);
    await focus.finishPlayback(watch);
    expect(frame.calls, ['play', 'pause', 'close']);
    expect(controller.needsVideoPresentation, isFalse);
    expect(controller.playing, isFalse);
    expect(playback.nativeTracks, isEmpty);
  });

  test(
    'interruption while starting cannot be reclaimed by a late start',
    () async {
      final focus = MediaAudioCoordinator.instance;
      Future<void> watch() async {}
      focus.registerVideoPauser(watch);
      addTearDown(() => focus.unregisterVideoPauser(watch));
      final songs = await controller.catalog.load('');
      final pending = controller.start(songs, 0);
      expect(await focus.claimForPlayback(watch), isTrue);
      await pending;
      expect(focus.activeOwner, MediaAudioOwner.video);
      expect(controller.playing, isFalse);
      expect(
        (playback.commands.firstWhere((c) => c.$1 == 'setQueue').$2
            as Map)['paused'],
        isTrue,
      );
      await focus.finishPlayback(watch);
      expect(controller.playing, isFalse);
    },
  );

  test('shuffled audio clearing keeps the played prefix, not physical queue indices', () async {
    final songs = await controller.catalog.load('');
    final tracks = [...songs, MusicTrack.fromApi(_track('C'))!];
    await controller.start(tracks, 2);
    await controller.toggleShuffle();
    expect(controller.hasUpcoming, isTrue);
    playback.publish('A', 0, shuffle: true);
    await controller.clearUpNext();
    expect(controller.hasUpcoming, isFalse);
    expect(controller.queue, [tracks.first, tracks.last]);
    expect(controller.current, tracks.first);
    expect(playback.commands.last.$2, [1]);
  });

  test(
    'offline recovery retains progress and never restarts after explicit pause',
    () async {
      final songs = await controller.catalog.load('');
      await controller.start(songs, 0);
      playback.publish('A', 0, position: 23456);
      void disconnect() {
        playback.updates.add({'online': false});
        playback.updates.add({
          'id': 'A',
          'index': 0,
          'repeat': 0,
          'error': 'network',
          'request': playback.request,
        });
      }

      disconnect();
      expect(controller.failed, isTrue);
      playback.updates.add({'online': true});
      await Future<void>.delayed(Duration.zero);
      expect(controller.position.value, 23456);
      expect(controller.playing, isTrue);
      expect(controller.playCounts['A'], 1);
      disconnect();
      await controller.pause();
      playback.updates.add({'online': true});
      await Future<void>.delayed(Duration.zero);
      expect(controller.playing, isFalse);
      expect(controller.failed, isTrue);
      await controller.toggle();
      expect(controller.position.value, 23456);
      expect(controller.playing, isTrue);
    },
  );

  test(
    'expired source is re-opened once, stale controls are ignored',
    () async {
      final songs = await controller.catalog.load('');
      await controller.start(songs, 0);
      playback.publish('A', 0, position: 34567);
      final first = playback.request;
      void expire() => playback.updates.add({
        'id': 'A',
        'index': 0,
        'repeat': 0,
        'expired': true,
        'error': 'HTTP',
        'request': playback.request,
      });
      expire();
      await Future<void>.delayed(Duration.zero);
      expect(playback.request, isNot(first));
      expect(controller.position.value, 34567);
      playback.updates.add({'remoteCommand': 'stop', 'request': first});
      expect(controller.current?.id, 'A');
      expire();
      await Future<void>.delayed(Duration.zero);
      expect(controller.failed, isTrue);
      expect(playback.commands.where((c) => c.$1 == 'setQueue'), hasLength(2));
    },
  );

  test('collection shuffle is a real playback mode; play all resets it, crossfade stays audio-only', () async {
    final songs = await controller.catalog.load('');
    controller.preferences.crossfadeSeconds = 4;
    await controller.playCollection(songs, shuffled: true);
    expect(controller.shuffle, isTrue);
    expect(controller.queue, songs);
    expect((playback.commands.last.$2 as Map)['crossfadeSeconds'], 4);
    await controller.playNext(songs[1 - controller.index]);
    expect(playback.commands.last, ('prioritize', 1));
    await controller.playCollection(songs);
    expect(controller.shuffle, isFalse);
    expect(controller.current, songs.first);
    controller.preferences.crossfadeSeconds = 8;
    expect((playback.commands.last.$2 as Map)['crossfadeSeconds'], 8);
    await controller.playCollection([songs.first, _video('video000084')]);
    expect((playback.commands.last.$2 as Map)['crossfadeSeconds'], 0);
    expect(playback.nativeTracks, isNot(contains('video000084')));
  });

  test('disabling session restoration drops the checkpoint without erasing the library', () async {
    final track = _video('video000085');
    await controller.start([track], 0);
    final frame = _Video();
    controller.attachVideo(controller.videoRequest, frame);
    controller.videoReady(frame);
    controller.videoUpdate(frame, 1, 61000, 180000);
    controller.preferences.resumeSession = false;
    await box.flush();
    final restored = MusicController(
      storage: box,
      playback: _Playback(),
      catalog: controller.catalog,
    );
    addTearDown(restored.dispose);
    expect(restored.current, isNull);
    expect(restored.history.single.id, track.id);
  });

  test(
    'mixed shuffle clears unplayed occurrences, not the physical suffix',
    () async {
      final audio = await controller.catalog.load('');
      final first = _video('video000077');
      final last = _video('video000078');
      await controller.start([first, ...audio, last], 3);
      await controller.toggleShuffle();
      expect(controller.current, same(last));
      expect(controller.hasUpcoming, isTrue);
      await controller.playNext(first);
      await controller.next();
      expect(controller.current, same(first));
      await controller.clearUpNext();
      expect(controller.hasUpcoming, isFalse);
      expect(controller.queue, [last, first]);
      expect(playback.commands, isEmpty);
      await controller.previous();
      expect(controller.current, same(last));
      await controller.next();
      expect(controller.current, same(first));
    },
  );

  test(
    'a pending iframe close gates every competing audio selection',
    () async {
      final audio = await controller.catalog.load('');
      final frame = _Video()..closing = Completer<void>();
      await controller.start([_video('video000099')], 0);
      controller.attachVideo(controller.videoRequest, frame);
      controller.videoReady(frame);
      controller.videoUpdate(frame, 1, 5000, 210000);
      final first = controller.start(audio, 0);
      final second = controller.start(audio, 1);
      await Future<void>.delayed(Duration.zero);
      expect(playback.commands, isEmpty);
      frame.closing!.complete();
      await Future.wait([first, second]);
      expect(controller.current, same(audio.last));
      expect(playback.commands.map((c) => c.$1), ['setQueue']);
      expect((playback.commands.single.$2 as Map)['index'], 1);
      expect(frame.calls, ['play', 'close']);
    },
  );

  test('manual pause rejects late YouTube play and end after a call', () async {
    final first = _video('video000090');
    final frame = _Video();
    await controller.start([first, _video('video000091')], 0);
    controller.attachVideo(controller.videoRequest, frame);
    controller.videoReady(frame);
    controller.videoUpdate(frame, 1, 9500, 210000);
    final call = (await AudioSessionManager.instance.acquire(AudioUse.call))!;
    addTearDown(call.release);
    await controller.pause();
    await call.release();
    controller.videoUpdate(frame, 1, 9800, 210000);
    controller.videoUpdate(frame, 0, 210000, 210000);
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
      final a = _video('video000030');
      final b = _video('video000031');
      final c = _video('video000032');
      final frame = _Video();
      await controller.start([a], 0);
      await controller.toggleShuffle();
      controller.attachVideo(controller.videoRequest, frame);
      controller.videoReady(frame);
      controller.relatedNotifier.value = [b, c];
      controller.videoUpdate(frame, 1, 2000, 210000);
      expect(controller.current, same(a));
      expect(controller.queue.skip(1), unorderedEquals([b, c]));
      controller.setAutoplay(false);
      expect(controller.queue, [a]);
      controller.setAutoplay(true);
      await controller.playNext(c);
      await controller.cycleRepeat();
      expect(controller.queue, [a, c]);
      controller.videoUpdate(frame, 0, 210000, 210000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, same(a));
      expect(controller.position.value, 0);
      await controller.cycleRepeat();
      final replay = _Video();
      controller.attachVideo(controller.videoRequest, replay);
      controller.videoReady(replay);
      controller.videoUpdate(replay, 0, 210000, 210000);
      await Future<void>.delayed(Duration.zero);
      expect(controller.current, same(c));
      final last = _Video();
      controller.attachVideo(controller.videoRequest, last);
      controller.videoReady(last);
      controller.videoUpdate(last, 0, 210000, 210000);
      expect(controller.current, same(a));
      expect(playback.commands, isEmpty);
    },
  );

  test('mixed queue advances across providers without forwarding video media to audio', () async {
    final audio = await controller.catalog.load('');
    final video = _video('video000001');
    await controller.start(audio, 0);
    await controller.playNext(video);
    playback.publish('A', 0, playing: false, ended: true);
    await Future<void>.delayed(Duration.zero);
    expect(controller.current, same(video));
    expect(controller.needsVideoPresentation, isTrue);
    expect(controller.playing, isFalse);
    expect(controller.history.single.id, 'A');
    final player = _Video();
    expect(controller.attachVideo(controller.videoRequest, player), isTrue);
    controller.videoReady(player);
    expect(player.calls, ['play']);
    expect(controller.playing, isFalse);
    controller.videoUpdate(player, 1, 5000, 200000);
    expect(controller.position.value, 5000);
    expect(controller.duration, 200000);
    expect(controller.playing, isTrue);
    expect(controller.history.first, same(video));
    await controller.previous();
    expect(player.calls.last, 'seek:0');
    await controller.seek(999999);
    expect(player.calls.last, 'seek:200000');
    controller.videoUpdate(player, 0, 200000, 200000);
    await Future<void>.delayed(Duration.zero);
    expect(player.calls.last, 'close');
    expect(controller.current?.id, 'B');
    expect(controller.playing, isTrue);
    expect(playback.nativeTracks, ['A', 'B', 'B']);
    controller.videoUpdate(player, 2, 1200, 200000);
    expect(controller.playing, isTrue);
    expect(controller.position.value, 0);
  });

  test('late notifications cannot replace a restarted session, even for the same track', () async {
    final tracks = await controller.catalog.load('');
    await controller.start(tracks, 0);
    final old = playback.request!;
    await controller.start(tracks, 0);
    playback.publish('A', 0, session: old, playing: false, position: 34000);
    playback.publish('B', 1, session: old);
    playback.publish('', -1, session: old);
    expect(controller.current?.id, 'A');
    expect(controller.position.value, 0);
    expect(controller.playing, isTrue);
    expect(controller.history.single.id, 'A');
  });

  test(
    'closing an iframe pauses the session and stale callbacks cannot revive it',
    () async {
      final track = _video('video000002');
      final player = _Video();
      await controller.start([track], 0);
      final first = controller.videoRequest;
      controller.attachVideo(first, player);
      controller.videoReady(player);
      controller.videoUpdate(player, 1, 4100, 199000);
      controller.hideVideo(first);
      controller.videoUpdate(player, 1, 6300, 199000);
      expect(player.calls.last, 'close');
      expect(controller.playing, isFalse);
      expect(controller.loading, isFalse);
      expect(controller.position.value, 4100);
      expect(controller.needsVideoPresentation, isFalse);
      await controller.toggle();
      expect(controller.needsVideoPresentation, isTrue);
      expect(controller.attachVideo(first, player), isFalse);
      final second = _Video();
      controller.attachVideo(controller.videoRequest, second);
      controller.videoReady(second);
      controller.videoUpdate(second, 1, 4500, 199000);
      controller.videoUnavailable(first);
      expect(controller.failed, isFalse);
      await controller.stop();
      controller.videoUpdate(second, 1, 7000, 199000);
      expect(controller.current, isNull);
      expect(controller.playing, isFalse);
    },
  );

  test(
    'iframe rates follow reported capabilities, not the previous player',
    () async {
      final frame = _Video();
      await controller.start([_video('video000007'), _video('video000008')], 0);
      controller.attachVideo(controller.videoRequest, frame);
      controller.videoRates(frame, [1, .5, 1.5, 1.5]);
      controller.videoReady(frame);
      controller.setSpeed(1.25);
      expect(frame.calls, ['play']);
      controller.setSpeed(1.5);
      expect(frame.calls.last, 'speed:1.5');
      controller.videoRateChanged(frame, 1.5);
      expect(controller.speed, 1.5);
      await controller.next();
      controller.videoRates(frame, [1, 2]);
      expect(controller.speeds, isEmpty);
      final next = _Video();
      controller.attachVideo(controller.videoRequest, next);
      controller.videoRates(next, [1, 1.5]);
      controller.videoReady(next);
      expect(next.calls, ['speed:1.5', 'play']);
    },
  );

  test(
    'resume uses iframe duration when catalog duration was unknown',
    () async {
      final song = MusicTrack.youtube(
        videoId: 'video000042',
        title: 'Concert',
        artist: 'Studio',
      )!;
      controller.preferences.resumeSession = true;
      await controller.start([song], 0);
      final frame = _Video();
      controller.attachVideo(controller.videoRequest, frame);
      controller.videoReady(frame);
      controller.videoUpdate(frame, 1, 42100, 180000);
      controller.hideVideo(controller.videoRequest);
      await box.flush();
      final restored = MusicController(
        storage: box,
        catalog: controller.catalog,
        playback: _Playback(),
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
      ..normalize = true
      ..resumeOnFocus = false
      ..preloadNext = false
      ..cacheLimit = 32
      ..swipeTracks = false;
    controller.setPlayerStyle(MusicPlayerStyle.cassette);
    final frame = _Video();
    await controller.start([_video('video000011'), _video('video000012')], 1);
    controller.attachVideo(controller.videoRequest, frame);
    controller.videoReady(frame);
    controller.videoUpdate(frame, 1, 18000, 210000);
    controller.setLyricsOffset(750);
    await controller.toggleShuffle();
    await controller.cycleRepeat();
    controller.hideVideo(controller.videoRequest);
    await box.flush();
    final engine = _Playback();
    final restored = MusicController(
      storage: box,
      catalog: MusicCatalog(
        client: MockClient((_) async => fail('Restore must not start audio')),
      ),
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
    expect(restored.preferences.normalize, isTrue);
    expect(restored.preferences.resumeOnFocus, isFalse);
    expect(restored.preferences.preloadNext, isFalse);
    expect(restored.preferences.cacheLimit, 32);
    expect(restored.preferences.swipeTracks, isFalse);
    expect(restored.playerStyle, MusicPlayerStyle.cassette);
    expect(restored.shuffle, isTrue);
    expect(restored.repeat, 1);
    expect(restored.playing, isFalse);
    expect(restored.needsVideoPresentation, isFalse);
    expect(restored.history, isEmpty);
    expect(restored.playCounts, isEmpty);
    expect(engine.nativeTracks, isEmpty);
    await restored.toggle();
    expect(restored.needsVideoPresentation, isTrue);
  });

  test(
    'only the current iframe receives the latest seek during startup',
    () async {
      final first = _Video();
      final second = _Video();
      await controller.start([_video('video000007'), _video('video000008')], 0);
      controller.attachVideo(controller.videoRequest, first);
      await controller.seek(10000);
      await controller.next();
      controller.attachVideo(controller.videoRequest, second);
      controller.videoReady(first);
      expect(first.calls, ['close']);
      expect(controller.position.value, 0);
      await controller.seek(20000);
      await controller.seek(35000);
      expect(controller.position.value, 35000);
      expect(second.calls, isEmpty);
      controller.videoReady(second);
      expect(second.calls, ['seek:35000', 'play']);
      expect(controller.history, isEmpty);
      controller.videoUnavailable(controller.videoRequest, external: true);
      expect(controller.videoExternal, isTrue);
      expect(controller.loading, isFalse);
      expect(second.calls.last, 'close');
    },
  );

  test(
    'reorder, sleep at end and replay keep the current video selected',
    () async {
      final audio = await controller.catalog.load('');
      final track = _video('video000003');
      await controller.start([audio.first, track, audio.last], 1);
      await controller.playNext(audio.first);
      expect(controller.queue, [track, ...audio]);
      expect(controller.current, same(track));
      final player = _Video();
      controller.attachVideo(controller.videoRequest, player);
      controller.videoReady(player);
      controller.videoUpdate(player, 1, 4500, 200000);
      controller.setSleepTimerEndOfTrack();
      controller.videoUpdate(player, 0, 200000, 200000);
      expect(controller.sleepTimer.value.active, isFalse);
      expect(controller.playing, isFalse);
      expect(controller.current, same(track));
      expect(playback.nativeTracks, isEmpty);
      await controller.toggle();
      expect(controller.needsVideoPresentation, isTrue);
      expect(controller.position.value, 0);
      expect(controller.current, same(track));
    },
  );

  test('editing duplicate playlist entries persists order without changing the active queue', () async {
    final songs = await controller.catalog.load('');
    await controller.start(songs, 0);
    controller.createPlaylist('Mix', [songs.first, songs.last, songs.first]);
    controller.reorderPlaylist('Mix', 0, 2);
    controller.removePlaylistTrack('Mix', 1);
    expect(controller.queue, songs);
    await box.flush();
    final reopened = MusicController(
      storage: box,
      playback: _Playback(),
      catalog: controller.catalog,
    );
    addTearDown(reopened.dispose);
    expect(reopened.playlists['Mix']?.map((t) => t.id), ['B', 'A']);
  });

  test(
    'playlist rename cannot silently overwrite another collection',
    () async {
      final tracks = await controller.catalog.load('');
      controller.createPlaylist('Morning', [tracks.first]);
      controller.createPlaylist('Evening', [tracks.last]);
      controller.renamePlaylist('Morning', ' Evening ');
      controller.renamePlaylist('Morning', ' Morning ');
      expect(controller.playlists['Morning']?.single.id, 'A');
      expect(controller.playlists['Evening']?.single.id, 'B');
    },
  );

  test(
    'repeated queue entries stay distinct through reorder and removal',
    () async {
      final song = _video('video000024');
      final other = _video('video000025');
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

  test('autoplay respects repeat, provider boundaries, explicit clearing and resume', () async {
    final seed = _video('video000021');
    final next = _video('video000022');
    final audio = await controller.catalog.load('');
    final frame = _Video();
    await controller.start([seed], 0);
    controller.attachVideo(controller.videoRequest, frame);
    controller.videoReady(frame);
    controller.relatedNotifier.value = [seed, next, next, audio.first];
    await controller.cycleRepeat();
    controller.videoUpdate(frame, 1, 2000, 210000);
    expect(controller.queue, [seed]);
    await controller.cycleRepeat();
    await controller.cycleRepeat();
    expect(controller.queue, [seed, next]);
    await controller.clearUpNext();
    controller.videoUpdate(frame, 2, 3000, 210000);
    controller.videoUpdate(frame, 1, 4000, 210000);
    expect(controller.queue, [seed]);
    controller.setAutoplay(false);
    controller.setAutoplay(true);
    expect(controller.queue, [seed, next]);
    expect(playback.nativeTracks, isEmpty);
  });

  test('sleep fade can be disabled mid-song, extended and cancelled without pausing', () async {
    final frame = _Video();
    await controller.start([_video('video000031')], 0);
    controller.attachVideo(controller.videoRequest, frame);
    controller.videoReady(frame);
    controller.setSleepTimerEndOfTrack();
    controller.videoUpdate(frame, 1, 204000, 210000);
    expect(controller.sleepTimer.value.windDownFactor, closeTo(.5, .001));
    expect(double.parse(frame.calls.last.split(':').last), closeTo(.5, .001));
    controller.preferences.windDown = false;
    expect(frame.calls.last, 'volume:1.0');
    controller.videoUpdate(frame, 1, 208000, 210000);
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
      for (var n = 0; n < 8; n++) MusicTrack.fromApi(_track('song$n'))!,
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
        playback: _Playback(),
        catalog: controller.catalog,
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
      expect(find.text('Private list'), findsNothing);
      await tester.ensureVisible(find.text('Anime radio'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Anime radio'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Play all'));
      await tester.tap(find.text('Play all'));
      await tester.pumpAndSettle();
      expect(music.queue.map((t) => t.id), ['soundtrackB', 'soundtrackA']);
      expect(music.current?.id, 'soundtrackB');
      expect(music.needsVideoPresentation, isTrue);
      await tester.tap(find.text('Shuffle'));
      await tester.pumpAndSettle();
      expect(music.shuffle, isTrue);
      expect(music.queue.map((t) => t.id), ['soundtrackB', 'soundtrackA']);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  Future<MusicController> widgetMusic() async {
    final storage = await Hive.openBox(
      'video_widget_library',
      bytes: Uint8List(0),
    );
    final music = MusicController(
      storage: storage,
      playback: _Playback(),
      catalog: controller.catalog,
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
      final music = await widgetMusic();
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(375, 812);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final tracks = await music.catalog.load('');
      await music.start(tracks, 0);
      music.preferences
        ..wavySeek = true
        ..remainingTime = false;
      music.lyricsNotifier.value = const LyricsData(
        trackId: 'A',
        source: 'LRC',
        syncedLines: [
          LyricsLine(timeMs: 0, text: 'First verse'),
          LyricsLine(timeMs: 60000, text: 'Second verse'),
        ],
      );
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
      expect(music.queue.map((track) => track.id), ['B', 'A']);
      expect(music.current?.id, 'A');
      await tester.tap(find.byTooltip('Save queue'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Road trip');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await music.remove(0);
      expect(music.playlists['Road trip']?.map((track) => track.id), [
        'B',
        'A',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'missing API key shows retry without silently switching providers',
    (tester) async {
      await tester.runAsync(loadNovaFonts);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(430, 932);
      tester.view.padding = const FakeViewPadding(top: 48, bottom: 24);
      tester.view.viewPadding = tester.view.padding;
      addTearDown(tester.view.reset);
      final music = await widgetMusic();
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
      expect(find.byTooltip('Music source'), findsOneWidget);
      expect(find.text('Audius audio'), findsNothing);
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
      playback: _Playback(),
      catalog: controller.catalog,
      repository: MusicRepository(
        audiusCatalog: controller.catalog,
        dataApi: YouTubeDataApiClient(
          apiKey: 'test-only',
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
    music.createPlaylist(playlist, [MusicTrack.fromApi(_track('A'))!]);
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
    expect(find.textContaining('YouTube'), findsNothing);
    expect(find.text(playlist), findsOneWidget);
    await tester.tap(find.text(playlist));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Soundtrack A'));
    await tester.tap(find.text('Soundtrack A'));
    await tester.pumpAndSettle();
    expect(music.current?.id, 'A');
    expect(requests, hasLength(1));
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
      await tester.runAsync(loadNovaFonts);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(393, 852);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final storage = await Hive.openBox('music_denied', bytes: Uint8List(0));
      var chartAvailable = false;
      final music = MusicController(
        storage: storage,
        playback: _Playback(),
        catalog: controller.catalog,
        repository: MusicRepository(
          audiusCatalog: controller.catalog,
          dataApi: YouTubeDataApiClient(
            apiKey: 'test-only',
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
        final track = MusicTrack.fromStorage({
          'id': id,
          'title': title,
          'artist': artist,
          'art': art,
          'path': '/artist/$id',
          'seconds': 192,
        })!;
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
      }
      await music.pause();
      music.position.value = 42000;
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
      expect(requests.last.host, 'api.audius.co');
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
        expect(title.left, greaterThanOrEqualTo(0));
        expect(title.right, lessThanOrEqualTo(width));
        expect(
          tester.getSize(find.byTooltip('Music source')).shortestSide,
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
      expect(requests, hasLength(4));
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
      expect(requests.map((uri) => uri.pathSegments.last), [
        'videos',
        'search',
        'videos',
        'videos',
        'search',
      ]);
      expect(find.text('Night rides'), findsOneWidget);
      expect(find.text('Night Train'), findsOneWidget);
      expect(find.text('Paper Lanterns'), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Night Train'));
      await tester.tap(find.text('Night Train'));
      await tester.pumpAndSettle();
      expect(music.current?.id, 'neon');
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
        'galaxy',
        'neon',
        'anime',
      ]);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('playlist edits preserve duplicate occurrences and empty lists', (
    tester,
  ) async {
    final music = await widgetMusic();
    final tracks = await music.catalog.load('');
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
    expect(music.playlists['Weekend']?.map((t) => t.id), ['B', 'A']);
    await tester.tap(find.byTooltip('Move song').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move up'));
    await tester.pumpAndSettle();
    expect(music.playlists['Weekend']?.map((t) => t.id), ['A', 'B']);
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
    expect(music.playlists['Weekend']?.single.id, 'B');
    expect(find.text('Soundtrack B'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('paused Audius track appears in Continue Listening', (
    tester,
  ) async {
    final music = await widgetMusic();
    final tracks = await music.catalog.load('');
    await music.start(tracks, 0);
    await music.pause();
    music.position.value = 42000;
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

  testWidgets('Audius audio browses and plays without a YouTube key', (
    tester,
  ) async {
    final music = await widgetMusic();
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
    await tester.tap(find.byTooltip('Music source'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Audius audio'));
    await tester.pumpAndSettle();
    expect(find.text('Soundtrack A'), findsWidgets);
    expect(
      find.text('YouTube is not available in this version of Nova.'),
      findsNothing,
    );
    expect(
      requests.any((uri) => uri.host == 'youtube.googleapis.com'),
      isFalse,
    );
    await tester.enterText(find.byType(TextField), 'Soundtrack');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('Videos'), findsNothing);
    expect(find.text('Albums'), findsNothing);
    await tester.tap(find.text('Soundtrack A').last);
    await tester.pumpAndSettle();
    expect(music.current?.isAudius, isTrue);
    expect(music.playing, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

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
      await music.start(await music.catalog.load(''), 0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Soundtrack A').last);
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
      expect(music.current?.id, 'A');
      expect(music.playing, isTrue);
    },
  );

  testWidgets('Lyrics First appearance preview follows the active lyric', (
    tester,
  ) async {
    final music = await widgetMusic();
    final tracks = await music.catalog.load('');
    await music.start(tracks, 0);
    music.setPlayerStyle(MusicPlayerStyle.lyricsFirst);
    music.lyricsNotifier.value = const LyricsData(
      trackId: 'A',
      source: 'LRC',
      syncedLines: [
        LyricsLine(timeMs: 0, text: 'First preview verse'),
        LyricsLine(timeMs: 60000, text: 'Second preview verse'),
      ],
    );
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
    music.position.value = 65000;
    await tester.pumpAndSettle();
    expect(find.text('Second preview verse'), findsOneWidget);
    expect(find.text('First preview verse'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
    'Android notifications follow the confirmed iframe and audio background setting',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final storage = await Hive.openBox(
        'music_background',
        bytes: Uint8List(0),
      );
      final engine = _AndroidPlayback();
      final music = MusicController(
        storage: storage,
        playback: engine,
        catalog: controller.catalog,
      );
      addTearDown(() async {
        music.dispose();
        await storage.close();
      });
      await music.start([_video('video000067')], 0);
      expect(engine.commands.where((c) => c.$1 == 'youtubeState'), isEmpty);
      final frame = _Video();
      music.attachVideo(music.videoRequest, frame);
      music.videoReady(frame);
      music.videoUpdate(frame, 1, 14000, 210000);
      expect(engine.commands.last.$1, 'youtubeState');
      expect((engine.commands.last.$2 as Map)['playing'], isTrue);
      engine.updates.add({'youtubeCommand': 'pause'});
      await tester.pump();
      expect(frame.calls.last, 'pause');
      music.hideVideo(music.videoRequest);
      expect(engine.commands.last.$1, 'clearYouTube');
      engine.updates.add({'youtubeCommand': 'play'});
      await tester.pump();
      expect(music.needsVideoPresentation, isFalse);
      final tracks = await music.catalog.load('');
      await music.start(tracks, 0);
      engine.publish('A', 0, position: 45000);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(music.playing, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      music.preferences.backgroundAudio = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      expect(music.playing, isFalse);
      expect(engine.commands.last.$1, 'pause');
      engine.publish('A', 0, position: 46000);
      expect(music.position.value, 45000);
      expect(music.playing, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(music.playing, isFalse);
      expect(music.position.value, 45000);
      expect(
        (storage.get('music.preferences') as Map)['backgroundAudio'],
        isFalse,
      );
    },
  );

  testWidgets(
    'a slow cold WebView still has time to buffer and retries from its last confirmed position',
    (tester) async {
      final music = await widgetMusic();
      await music.start([_video('video000006')], 0);
      final player = _Video();
      music.attachVideo(music.videoRequest, player);
      await tester.pump(const Duration(seconds: 16));
      music.videoReady(player);
      music.videoUpdate(player, 3, 0, 220000);
      await tester.pump(const Duration(seconds: 7));
      music.videoUpdate(player, 1, 9000, 220000);
      expect(music.playing, isTrue);
      expect(music.history.single.id, 'video000006');
      music.videoUpdate(player, 3, 9100, 220000);
      await tester.pump(const Duration(seconds: 12));
      music.videoUpdate(player, 3, 14000, 220000);
      await tester.pump(const Duration(seconds: 10));
      expect(music.failed, isFalse);
      music.videoUpdate(player, 3, 14000, 220000);
      await tester.pump(const Duration(seconds: 11));
      expect(music.failed, isTrue);
      await music.toggle();
      expect(music.position.value, 14000);
      expect(music.duration, 220000);
      expect(music.needsVideoPresentation, isTrue);
      await music.stop();
    },
  );
  testWidgets(
    'no provider confirmation times out; retry starts a fresh session',
    (tester) async {
      final controller = await widgetMusic();
      await controller.start([_video('video000004')], 0);
      final player = _Video();
      controller.attachVideo(controller.videoRequest, player);
      controller.videoReady(player);
      controller.videoUpdate(player, 3, 0, 0);
      await tester.pump(const Duration(seconds: 21));
      expect(controller.failed, isTrue);
      expect(controller.loading, isFalse);
      expect(controller.playing, isFalse);
      expect(controller.history, isEmpty);
      expect(player.calls.last, 'close');
      await controller.toggle();
      expect(controller.failed, isFalse);
      expect(controller.needsVideoPresentation, isTrue);
      await controller.stop();
    },
  );

  testWidgets(
    'unsupported YouTube offers the official link without claiming playback',
    (tester) async {
      final controller = await widgetMusic();
      final track = _video('video000005');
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
      expect(find.text('Watch on YouTube'), findsOneWidget);
      expect(find.byType(MusicArtDesign), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byType(MusicArtDesign)).dy,
        lessThan(tester.getTopLeft(find.byType(MusicVideoFallback)).dy),
      );
      expect(controller.playing, isFalse);
      expect(controller.loading, isFalse);
      expect(controller.history, isEmpty);
      expect(controller.videoExternal, isTrue);
      tester.view.physicalSize = const Size(812, 375);
      await tester.pumpAndSettle();
      expect(find.text('Watch on YouTube'), findsOneWidget);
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

  test(
    'mixed library keeps YouTube order, offset and legacy records across edits',
    () async {
      await box.put('theme', 7);
      final old = (await controller.catalog.load('')).first.toMap();
      final song = _video('video000076');
      final mixed = [old, song.toMap()];
      await box.putAll({
        'music.favorites': mixed,
        'music.history': mixed,
        'music.playlists': {
          'Old': [old],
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
      final restored = MusicController(
        storage: box,
        playback: _Playback(),
        catalog: controller.catalog,
      );
      addTearDown(restored.dispose);
      expect(restored.current?.id, song.id);
      expect(restored.position.value, 14000);
      expect(restored.index, 0);
      expect(restored.queue.single.id, song.id);
      expect(restored.playlists.keys, ['Night']);
      expect(restored.playlists['Night']?.single.id, song.id);
      expect(restored.favorites.single.id, song.id);
      expect(restored.history.single.id, song.id);
      restored.editPlaylist('Night', song, remove: true);
      restored.favorite(song);
      await box.flush();
      expect((box.get('music.playlists') as Map)['Old'], [old]);
      expect(box.get('theme'), 7);
      final reopened = MusicController(
        storage: box,
        playback: _Playback(),
        catalog: controller.catalog,
      );
      addTearDown(reopened.dispose);
      expect(reopened.playlists.keys, ['Night']);
      expect(reopened.playlists['Night'], isEmpty);
      expect(reopened.favorites, isEmpty);
    },
  );

  testWidgets(
    'shelves reserve scaled space for artwork and both caption lines',
    (tester) async {
      final track = MusicTrack.fromApi(_track('A'))!;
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
      final widgetPlayback = _Playback();
      final widgetController = MusicController(
        storage: memBox,
        playback: widgetPlayback,
        catalog: controller.catalog,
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
      expect(find.textContaining('Audius'), findsNothing);
      expect(find.text('YouTube video'), findsNothing);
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
      await tester.pump(const Duration(milliseconds: 350));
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
      expect(widgetPlayback.nativeTracks, isEmpty);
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
      await tester.tap(find.byTooltip('Add to favorites'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(widgetController.favorites.single.id, 'soundtrackB');
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      expect(find.text('Nova Live'), findsOneWidget);
    },
  );
}
