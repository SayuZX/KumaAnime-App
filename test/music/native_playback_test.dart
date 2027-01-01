import 'package:audio_service/audio_service.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/music/services/music_audio_service.dart';
import 'package:kumaanime/core/music/services/music_session_focus.dart';

import 'music_fixtures.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final local = MusicTrack.audio(
    uri: Uri.parse('content://media/external/audio/media/45'),
    title: 'Field recording',
    artist: 'Local',
    seconds: 120,
  );
  final stream = MusicTrack.audio(
    uri: Uri.parse('https://library.example/sound.flac'),
    title: 'Test audio',
  );
  late Box box;
  late FocusBridge bridge;
  late MusicController music;
  late MusicAudioHandler handler;
  late List<bool> requests;

  void bindPlayer() {
    bridge = FocusBridge()..supportsBackgroundPlayback = true;
    requests = [];
    music = MusicController(
      storage: box,
      playback: bridge,
      repository: FixtureRepository(),
      sessionFocus: MusicSessionFocus.withActivation((active) async {
        requests.add(active);
        return true;
      }),
    );
    handler = MusicAudioHandler(music);
  }

  Future<void> open() async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    box = await Hive.openBox('native_audio', bytes: Uint8List(0));
    bindPlayer();
  }

  void resumeApp() {
    if (binding.lifecycleState == AppLifecycleState.paused) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    }
    if (binding.lifecycleState == AppLifecycleState.hidden) {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    }
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  }

  tearDown(() async {
    resumeApp();
    await handler.dispose();
    await box.close();
  });

  void report(String state, {int? request, int offset = 15000, String? error}) {
    bridge.updates.add({
      'request': request ?? music.playbackRequest,
      'musicState': state,
      'position': offset,
      'duration': 120000,
      'seekable': true,
      'error': error,
    });
  }

  Iterable<Map> sent(String method) => bridge.commands
      .where((command) => command.$1 == method)
      .map((command) => command.$2 as Map);

  test('only deliberate native sources survive storage; legacy and altered URIs are never substituted', () async {
    await open();
    for (final track in [local, stream]) {
      final restored = MusicTrack.fromStorage(track.addedNow().toMap())!;
      expect(restored.audioUri, track.audioUri);
      expect(restored.isYouTube, isFalse);
      expect(restored.source.hasScheme, isFalse);
      expect(
        MusicTrack.fromStorage({
          ...track.toMap(),
          'audioUri': 'https://other.example/another.mp3',
        }),
        isNull,
      );
    }
    for (final value in [
      'https://music.youtube.com/watch/sound.mp3',
      'https://redirect.googlevideo.com/sound.mp3',
      'content://media/documents/a',
      'http://library.example/sound.flac',
      'https://library.example/video.mp4',
      'https://library.example/stream.m3u8',
      'https://library.example/sound.mp3?ticket=expired',
      'https://person@library.example/song.ogg',
    ]) {
      await expectLater(
        music.addAudioStream(value, 'Private'),
        throwsFormatException,
      );
    }
    expect(music.audioLibrary, isEmpty);
    await music.playCollection(soundtracks());
    expect(
      requests,
      isEmpty,
      reason: 'Never steal OS focus from an official provider.',
    );
  });

  test(
    'media buttons and automatic advancement stay on one service after detach',
    () async {
      await open();
      await music.playCollection([local, stream]);
      await pumpEventQueue();
      expect(sent('connectAudio').single['uri'], local.audioUri.toString());
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.buffering,
      );
      expect(music.history, isEmpty);
      report('playing');
      await pumpEventQueue();
      expect(handler.mediaItem.value!.title, local.title);
      expect(handler.mediaItem.value!.id, isNot(contains('content:')));
      final request = music.playbackRequest;
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await handler.onTaskRemoved();
      await handler.click();
      report('paused');
      await pumpEventQueue();
      expect(music.playing, isFalse);
      await handler.click();
      report('playing', offset: 21000);
      await pumpEventQueue();
      expect(music.playing, isTrue);
      expect(music.playbackRequest, request);
      await handler.seek(const Duration(seconds: 58));
      expect(sent('seekMusic').last['milliseconds'], 58000);
      report('ended', offset: 120000);
      await pumpEventQueue();
      report('unavailable', request: request, error: 'permission');
      report('playing', offset: 2300);
      await pumpEventQueue();
      expect(music.current, same(stream));
      expect(music.position.value, 2300);
      expect(music.needsPlayerPresentation, isFalse);
      expect(handler.playbackState.value.queueIndex, 1);
      expect(handler.playbackState.value.playing, isTrue);
      expect(sent('connectAudio').map((e) => e['uri']), [
        local.audioUri.toString(),
        stream.audioUri.toString(),
      ]);
      expect(sent('connectMusic'), isEmpty);
      expect(music.playCounts[local.id], 1);
      await handler.click(MediaButton.previous);
      await pumpEventQueue();
      expect(music.current, same(local));
      await handler.click(MediaButton.next);
      await pumpEventQueue();
      expect(music.current, same(stream));
      await handler.stop();
      await pumpEventQueue();
      expect(requests.last, isFalse);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    },
  );

  testWidgets(
    'thirty minutes of background progress keep one media owner and release all timers',
    (tester) async {
      await open();
      final long = MusicTrack.audio(
        uri: local.audioUri!,
        title: 'Field study',
        seconds: 1900,
      );
      await music.playCollection([long]);
      await tester.pump();
      final request = music.playbackRequest;
      final metadata = handler.mediaItem.value;
      expect(metadata?.id, long.id);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      for (var seconds = 0; seconds <= 1800; seconds += 4) {
        if (seconds != 0) await tester.pump(const Duration(seconds: 4));
        bridge.updates.add({
          'request': request,
          'musicState': 'playing',
          'position': seconds * 1000,
          'duration': 1900000,
          'seekable': true,
        });
      }
      await tester.pump();
      expect(music.position.value, 1800000);
      expect(music.playing, isTrue);
      expect(requests, [true]);
      expect(sent('connectAudio'), hasLength(1));
      expect(music.playCounts[long.id], 1);
      expect(handler.mediaItem.value, same(metadata));
      await handler.stop();
      await tester.pump(const Duration(minutes: 1));
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(requests, [true, false]);
      resumeApp();
    },
  );

  test(
    'a nested call cannot resume over system focus or a manual pause',
    () async {
      await open();
      await music.playCollection([local]);
      await pumpEventQueue();
      report('playing');
      await music.systemInterruption(begin: true, transient: true);
      expect(requests, [true]);
      final call = (await AudioSessionManager.instance.acquire(AudioUse.call))!;
      addTearDown(call.release);
      await music.systemInterruption(begin: false, transient: true);
      expect(sent('playMusic'), hasLength(1));
      await call.release();
      await pumpEventQueue();
      expect(sent('playMusic'), hasLength(2));
      report('playing', offset: 22000);
      final note = (await AudioSessionManager.instance.acquire(
        AudioUse.voiceNote,
        onInterrupt: () async {},
      ))!;
      addTearDown(note.release);
      await handler.pause();
      await note.release();
      await pumpEventQueue();
      expect(music.position.value, 22000);
      expect(sent('playMusic'), hasLength(2));
      expect(requests.last, isFalse);
    },
  );

  test('concurrent imports, mixed queue and position restore without playing on startup', () async {
    await open();
    await Future.wait([
      music.addAudioStream(stream.audioUri.toString(), stream.title),
      music.addAudioStream('https://library.example/b.ogg', 'B'),
    ]);
    expect(music.audioLibrary.map((t) => t.title), [stream.title, 'B']);
    await music.start([soundtracks().first, local, stream], 1);
    await pumpEventQueue();
    report('playing', offset: 32800);
    music.favorite(local);
    music.createPlaylist('Owned', [local, stream]);
    await handler.pause();
    await box.flush();
    final originalBox = box;
    box = await Hive.openBox('native_audio_restored', bytes: Uint8List(0));
    await box.putAll(originalBox.toMap());
    await handler.dispose();
    await originalBox.close();
    bindPlayer();
    expect(music.audioLibrary.map((t) => t.title), [stream.title, 'B']);
    expect(music.current!.audioUri, local.audioUri);
    expect(music.position.value, 32800);
    expect(music.playing, isFalse);
    expect(music.playlists['Owned']!.map((t) => t.audioUri), [
      local.audioUri,
      stream.audioUri,
    ]);
    expect(music.liked(local), isTrue);
    expect(music.queue.first.isYouTube, isTrue);
    await handler.play();
    await pumpEventQueue();
    expect(sent('seekMusic').single['milliseconds'], 32800);
    expect(sent('playMusic'), hasLength(1));
  });

  test(
    'document grants are not revoked while a playlist references the file',
    () async {
      await open();
      const channel = MethodChannel('app.kumaanime/music');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final released = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'pickAudio') {
          return [
            {'uri': local.audioUri.toString(), 'title': local.title},
          ];
        }
        released.add((call.arguments as Map)['uri'] as String);
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final tracks = await music.pickAudio();
      music.createPlaylist('Trip', tracks);
      await music.forgetAudio(tracks.single);
      expect(music.audioLibrary, isEmpty);
      expect(released, isEmpty);
      music.deletePlaylist('Trip');
      await pumpEventQueue();
      expect(released, [local.audioUri.toString()]);
    },
  );

  testWidgets(
    'retry reopens the stable source, never reopens after pause, and retains position',
    (tester) async {
      await open();
      await music.playCollection([stream]);
      await tester.pump();
      report('playing');
      final first = music.playbackRequest;
      report('unavailable', error: 'expired');
      await tester.pump(const Duration(milliseconds: 499));
      expect(sent('connectAudio'), hasLength(1));
      await tester.pump(const Duration(milliseconds: 1));
      expect(music.playbackRequest, isNot(first));
      expect(sent('seekMusic').last['milliseconds'], 15000);
      report('unavailable', request: first, error: 'network');
      report('unavailable', error: 'expired');
      expect(music.playbackError, 'expired');
      await music.toggle();
      await tester.pump();
      report('playing', offset: 27100);
      for (final delay in [500, 1000, 2000]) {
        final before = music.playbackRequest;
        report('unavailable', error: 'network');
        await tester.pump(Duration(milliseconds: delay - 1));
        expect(music.playbackRequest, before);
        await tester.pump(const Duration(milliseconds: 1));
        expect(music.playbackRequest, isNot(before));
      }
      report('unavailable', error: 'network');
      await tester.pump();
      expect(music.failed, isTrue);
      expect(music.position.value, 27100);
      await music.toggle();
      await tester.pump();
      report('playing', offset: 29200);
      report('unavailable', error: 'network');
      await music.pause();
      final paused = music.playbackRequest;
      await tester.pump(const Duration(seconds: 5));
      expect(music.playbackRequest, paused);
      expect(music.playing || music.loading, isFalse);
      await handler.stop();
      await tester.pump();
    },
  );

  test(
    'offline recovery reconnects once without replaying listening credit',
    () async {
      await open();
      await music.playCollection([stream]);
      await pumpEventQueue();
      report('playing');
      bridge.updates.add({'online': false});
      report('unavailable', error: 'network');
      expect(music.failed, isTrue);
      bridge.updates.add({'online': true});
      bridge.updates.add({'online': true});
      await pumpEventQueue();
      expect(sent('connectAudio'), hasLength(2));
      expect(sent('seekMusic').single['milliseconds'], 15000);
      report('playing', offset: 15100);
      expect(music.playCounts[stream.id], 1);
      expect(music.needsPlayerPresentation, isFalse);
    },
  );

  test('a denied focus lease is abandoned before a new request', () async {
    await open();
    final active = <bool>[];
    final lease = MusicSessionFocus.withActivation((value) async {
      active.add(value);
      return active.length > 1;
    });
    expect(await lease.acquire(1), isFalse);
    expect(await lease.acquire(2), isTrue);
    await lease.release(1);
    expect(active, [true, false, true]);
    await lease.release(2);
    expect(active.last, isFalse);
  });
}
