import 'dart:async';
import 'dart:typed_data';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/music.dart';
import 'package:kumaanime/core/music/services/music_audio_service.dart';

import 'music_fixtures.dart';

class _DelayedProvider extends FocusBridge {
  final pending = Completer<MusicTransport?>();

  @override
  Future<MusicTransport?> connect(int request, String videoId) =>
      pending.future;
}

class _Provider extends FocusBridge {
  _Provider() {
    supportsBackgroundPlayback = true;
  }

  @override
  Future<MusicTransport?> connect(int request, String videoId) async {
    if (unavailable) return null;
    return YouTubeMusicTransport(this, request);
  }

  void report(
    MusicController music,
    String state,
    int position, {
    int? request,
  }) {
    updates.add({
      'request': request ?? music.playbackRequest,
      'musicState': state,
      'position': position,
      'duration': 192000,
      'seekable': true,
    });
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late Box box;
  late _Provider provider;
  late MusicController music;
  late MusicAudioHandler handler;
  late StreamController<AudioInterruptionEvent> interruptions;
  late StreamController<void> noisy;

  setUp(() async {
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    box = await Hive.openBox('music_service', bytes: Uint8List(0));
    provider = _Provider();
    music = MusicController(
      storage: box,
      playback: provider,
      repository: FixtureRepository(),
    );
    interruptions = StreamController.broadcast(sync: true);
    noisy = StreamController.broadcast(sync: true);
    handler = MusicAudioHandler(
      music,
      interruptions: interruptions.stream,
      becomingNoisy: noisy.stream,
    );
  });

  tearDown(() async {
    await handler.dispose();
    await interruptions.close();
    await noisy.close();
    await box.close();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  Future<void> start() async {
    await music.playCollection(soundtracks());
    await pumpEventQueue();
    provider.report(music, 'playing', 12000);
    await pumpEventQueue();
  }

  test('minimize, lock/screen-off lifecycle and activity detach preserve an authorized session', () async {
    await start();
    final request = music.playbackRequest;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.detached,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
      provider.report(music, 'playing', music.position.value + 4000);
      await pumpEventQueue();
      expect(music.playbackRequest, request);
      expect(music.playing, isTrue);
      expect(handler.playbackState.value.playing, isTrue);
      expect(provider.commands.map((c) => c.$1), isNot(contains('closeMusic')));
    }
    await handler.onTaskRemoved();
    expect(music.playing, isTrue);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(music.position.value, 28000);
    expect(music.history.single.id, soundtracks().first.id);
  });

  test('a foreground-only transport is closed on minimize', () async {
    provider.supportsBackgroundPlayback = false;
    await start();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(music.playing, isFalse);
    expect(
      handler.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
    expect(provider.commands.map((c) => c.$1), contains('closeMusic'));
  });

  test(
    'media buttons, queue, position, shuffle and repeat share the controller',
    () async {
      await start();
      expect(
        handler.queue.value.map((item) => item.id),
        music.queue.map((t) => t.id),
      );
      expect(handler.mediaItem.value?.title, music.current!.title);
      await handler.seek(const Duration(seconds: 42));
      expect(music.position.value, 42000);
      expect((provider.commands.last.$2 as Map)['milliseconds'], 42000);
      await handler.pause();
      provider.report(music, 'paused', 42000);
      await pumpEventQueue();
      expect(handler.playbackState.value.playing, isFalse);
      await handler.play();
      provider.report(music, 'playing', 43000);
      await pumpEventQueue();
      expect(handler.playbackState.value.playing, isTrue);
      await Future.wait([
        handler.setRepeatMode(AudioServiceRepeatMode.one),
        handler.setRepeatMode(AudioServiceRepeatMode.all),
        handler.setShuffleMode(AudioServiceShuffleMode.all),
      ]);
      await pumpEventQueue();
      expect(music.repeat, 2);
      expect(music.shuffle, isTrue);
      expect(
        handler.playbackState.value.repeatMode,
        AudioServiceRepeatMode.all,
      );
      expect(
        handler.playbackState.value.shuffleMode,
        AudioServiceShuffleMode.all,
      );
      await handler.skipToQueueItem(1);
      await pumpEventQueue();
      provider.report(music, 'playing', 0);
      await pumpEventQueue();
      expect(handler.playbackState.value.queueIndex, 1);
      expect(handler.mediaItem.value?.id, soundtracks().last.id);
      await handler.skipToPrevious();
      await pumpEventQueue();
      expect(music.current!.id, soundtracks().first.id);
      await handler.skipToNext();
      await pumpEventQueue();
      expect(music.current!.id, soundtracks().last.id);
      await handler.stop();
      await pumpEventQueue();
      expect(handler.mediaItem.value, isNull);
      expect(handler.queue.value, isEmpty);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
    },
  );

  test(
    'provider denial has no phantom media session or listening credit',
    () async {
      provider.unavailable = true;
      await music.playCollection(soundtracks());
      await pumpEventQueue();
      expect(music.failed, isTrue);
      expect(handler.playbackState.value.playing, isFalse);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(handler.playbackState.value.controls, isEmpty);
      expect(music.history, isEmpty);
      expect(provider.commands.map((c) => c.$1), isNot(contains('openMusic')));
    },
  );

  test(
    'buffering preserves controls then provider failure ends the session',
    () async {
      await start();
      provider.report(music, 'buffering', 12000);
      await pumpEventQueue();
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.buffering,
      );
      expect(
        handler.playbackState.value.controls,
        contains(MediaControl.pause),
      );
      expect(music.position.value, 12000);
      provider.report(music, 'unavailable', -1);
      await pumpEventQueue();
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(handler.playbackState.value.playing, isFalse);
    },
  );

  test(
    'background completion advances once and rejects the old request',
    () async {
      await start();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      final old = music.playbackRequest;
      provider.report(music, 'ended', 192000);
      await pumpEventQueue();
      expect(music.index, 1);
      expect(music.needsPlayerPresentation, isFalse);
      provider.report(music, 'playing', 11000, request: old);
      expect(music.loading, isTrue);
      provider.report(music, 'playing', 0);
      await pumpEventQueue();
      expect(handler.playbackState.value.queueIndex, 1);
      expect(handler.mediaItem.value?.id, music.current!.id);
    },
  );

  for (final use in [
    AudioUse.video,
    AudioUse.voiceNote,
    AudioUse.recording,
    AudioUse.call,
  ]) {
    test(
      '${use.name} silences music and resumes once after releasing its lease',
      () async {
        await start();
        final lease = (await AudioSessionManager.instance.acquire(
          use,
          onInterrupt: () async {},
        ))!;
        expect(music.playing, isFalse);
        provider.report(music, 'playing', 13000);
        await pumpEventQueue();
        expect(music.position.value, 12000);
        expect(provider.commands.last.$1, 'pauseMusic');
        await lease.release();
        expect(provider.commands.last.$1, 'playMusic');
        provider.report(music, 'playing', 14000);
        expect(music.playing, isTrue);
        expect(music.position.value, 14000);
        expect(music.playCounts[music.current!.id], 1);
      },
    );
  }

  for (final label in ['anime', 'drama', 'film']) {
    test('$label Watch takes focus before its engine starts', () async {
      await start();
      final focus = MediaAudioCoordinator.instance;
      Future<void> video() async {}
      focus.registerVideoPauser(video);
      try {
        expect(await focus.claimForPlayback(video), isTrue);
        expect(music.playing, isFalse);
        expect(provider.commands.map((c) => c.$1), contains('pauseMusic'));
        await focus.finishPlayback(video);
        expect(provider.commands.last.$1, 'playMusic');
        provider.report(music, 'playing', 13000);
        expect(music.playing, isTrue);
        expect(music.needsPlayerPresentation, isFalse);
      } finally {
        focus.unregisterVideoPauser(video);
      }
    });
  }

  test(
    'transient focus gain resumes; a noisy route requires user action',
    () async {
      await start();
      interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      expect(music.playing, isFalse);
      interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.pause),
      );
      await pumpEventQueue();
      expect(provider.commands.last.$1, 'playMusic');
      provider.report(music, 'playing', 14000);
      expect(music.playing, isTrue);
      provider.report(music, 'playing', 15000);
      music.preferences.pauseOnDisconnect = false;
      noisy.add(null);
      await pumpEventQueue();
      expect(music.playing, isTrue);
      music.preferences.pauseOnDisconnect = true;
      noisy.add(null);
      await pumpEventQueue();
      expect(music.playing, isFalse);
    },
  );

  test(
    'manual pause cancels a system resume even after transient focus returns',
    () async {
      await start();
      interruptions.add(
        AudioInterruptionEvent(true, AudioInterruptionType.duck),
      );
      await handler.pause();
      interruptions.add(
        AudioInterruptionEvent(false, AudioInterruptionType.duck),
      );
      await pumpEventQueue();
      expect(music.loading, isFalse);
      expect(music.playing, isFalse);
      expect(provider.commands.where((c) => c.$1 == 'playMusic'), hasLength(1));
    },
  );

  test('permanent loss cannot be resumed by an unrelated gain', () async {
    await start();
    interruptions.add(
      AudioInterruptionEvent(true, AudioInterruptionType.unknown),
    );
    await pumpEventQueue();
    interruptions.add(
      AudioInterruptionEvent(false, AudioInterruptionType.pause),
    );
    await pumpEventQueue();
    expect(provider.commands.where((c) => c.$1 == 'playMusic'), hasLength(1));
    expect(handler.playbackState.value.playing, isFalse);
  });

  testWidgets(
    'a stalled provider connection times out and a late transport is closed',
    (tester) async {
      await tester.runAsync(() async {
        await handler.dispose();
        await pumpEventQueue();
      });
      final stalled = _DelayedProvider()..supportsBackgroundPlayback = true;
      music = MusicController(
        storage: box,
        playback: stalled,
        repository: FixtureRepository(),
      );
      handler = MusicAudioHandler(music);
      await music.playCollection(soundtracks());
      await tester.pump(const Duration(seconds: 21));
      expect(music.failed, isTrue);
      expect(music.history, isEmpty);
      expect(
        handler.playbackState.value.processingState,
        AudioProcessingState.idle,
      );
      expect(stalled.commands.map((c) => c.$1), contains('releaseFocus'));
      final late = TestTransport();
      stalled.pending.complete(late);
      await tester.pump();
      expect(late.calls, ['close']);
      expect(music.failed, isTrue);
    },
  );

  test('retired controllers cannot pause a replacement session', () async {
    await start();
    final oldRequest = music.playbackRequest;
    final secondProvider = _Provider();
    final replacement = MusicController(
      storage: box,
      playback: secondProvider,
      repository: FixtureRepository(),
    );
    try {
      await replacement.playCollection(soundtracks());
      await pumpEventQueue();
      secondProvider.report(replacement, 'playing', 1000);
      provider.report(music, 'playing', 20000, request: oldRequest);
      await pumpEventQueue();
      expect(music.playing, isFalse);
      expect(replacement.playing, isTrue);
      expect(provider.commands.map((c) => c.$1), contains('closeMusic'));
      await handler.dispose();
      expect(replacement.playing, isTrue);
    } finally {
      replacement.dispose();
    }
  });

  test(
    'provider duration refresh updates lock-screen metadata for the same ID',
    () async {
      await start();
      final request = music.playbackRequest;
      provider.updates.add({
        'request': request,
        'musicState': 'playing',
        'position': 13000,
        'duration': 214000,
        'seekable': true,
      });
      await pumpEventQueue();
      expect(handler.mediaItem.value?.duration, const Duration(seconds: 214));
    },
  );

  test('ordinary progress does not rebuild OS metadata every second', () async {
    await start();
    var metadataUpdates = 0;
    final subscription = handler.mediaItem.stream
        .skip(1)
        .listen((_) => metadataUpdates++);
    addTearDown(subscription.cancel);
    for (var offset = 12001; offset <= 12010; offset++) {
      provider.report(music, 'playing', offset);
      await Future<void>.value();
    }
    await pumpEventQueue();
    expect(metadataUpdates, 0);
  });
}
