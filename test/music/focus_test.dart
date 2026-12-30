import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/features/nova_world/launcher/nova_world_launch.dart';

void main() {
  final focus = MediaAudioCoordinator.instance;
  late List<String> actions;
  Future<void> pauseVideo() async => actions.add('pause video');

  setUp(() {
    actions = [];
    focus.registerVideoPauser(pauseVideo);
    focus.registerMusicPauser(() async => actions.add('pause music'));
    focus.registerMusicResume(
      () => () async {
        actions.add('resume');
        await focus.claimForMusic();
      },
    );
  });

  tearDown(() {
    focus.registerMusicResume(null);
    focus.registerMusicPauser(null);
    focus.registerVideoPauser(null);
    focus.release(focus.activeOwner);
  });

  test(
    'opening and closing Watch without playback leaves music alone',
    () async {
      await focus.finishPlayback(pauseVideo);
      expect(actions, isEmpty);
    },
  );

  test(
    'one interruption across pause and replay, one resume on exit',
    () async {
      expect(await focus.claimForPlayback(pauseVideo), isTrue);
      await pauseVideo();
      expect(await focus.claimForPlayback(pauseVideo), isTrue);
      expect(actions, ['pause music', 'pause video']);
      focus.unregisterVideoPauser(pauseVideo);
      await focus.finishPlayback(pauseVideo);
      await focus.finishPlayback(pauseVideo);
      expect(actions, ['pause music', 'pause video', 'resume']);
      expect(focus.activeOwner, MediaAudioOwner.music);
    },
  );

  test('ineligible and explicitly cancelled tracks stay paused', () async {
    await focus.claimForPlayback(pauseVideo);
    focus.cancelMusicResume();
    await focus.finishPlayback(pauseVideo);
    focus.registerMusicResume(() => null);
    await focus.claimForPlayback(pauseVideo);
    await focus.finishPlayback(pauseVideo);
    expect(actions, ['pause music', 'pause music']);
  });

  test('Nova World takeover cannot trigger a deferred resume', () async {
    await focus.claimForPlayback(pauseVideo);
    await focus.claimForMusic();
    await focus.claimForVideo();
    focus.release(MediaAudioOwner.video);
    await focus.finishPlayback(pauseVideo);
    expect(actions, ['pause music', 'pause video', 'pause music']);
    expect(focus.activeOwner, MediaAudioOwner.none);
  });

  test(
    'new music claim waits for pending pause and supersedes video',
    () async {
      final started = Completer<void>();
      final paused = Completer<void>();
      focus.registerMusicPauser(() async {
        started.complete();
        await paused.future;
        actions.add('pause music');
      });
      final video = focus.claimForPlayback(pauseVideo);
      await started.future;
      final music = focus.claimForMusic();
      paused.complete();
      expect(await video, isFalse);
      await music;
      await focus.finishPlayback(pauseVideo);
      expect(actions, ['pause music', 'pause video']);
      expect(focus.activeOwner, MediaAudioOwner.music);
    },
  );

  test(
    'switching from an active movie to Watch pauses the movie engine',
    () async {
      Future<void> movie() async => actions.add('pause movie');
      focus.registerVideoPauser(movie);
      expect(await focus.claimForPlayback(movie), isTrue);
      focus.registerVideoPauser(pauseVideo);
      expect(await focus.claimForPlayback(pauseVideo), isTrue);
      await focus.finishPlayback(movie);
      expect(focus.activeOwner, MediaAudioOwner.video);
      expect(actions, ['pause music', 'pause movie']);
      await focus.finishPlayback(pauseVideo);
      expect(actions, ['pause music', 'pause movie', 'resume']);
    },
  );

  test(
    'competing Watch requests silence the actual music owner exactly once',
    () async {
      await focus.claimForMusic();
      actions.clear();
      final first = focus.claimForPlayback(pauseVideo);
      Future<void> second() async => actions.add('pause second');
      focus.registerVideoPauser(second);
      final latest = focus.claimForPlayback(second);
      expect(await first, isFalse);
      expect(await latest, isTrue);
      expect(actions, ['pause music']);
      await focus.finishPlayback(second);
      expect(actions.last, 'resume');
    },
  );
  test('Watch handoff shares an already running music pause', () async {
    final started = Completer<void>();
    final paused = Completer<void>();
    focus.registerMusicPauser(() async {
      actions.add('pause music');
      started.complete();
      await paused.future;
    });
    final first = focus.claimForPlayback(pauseVideo);
    await started.future;
    Future<void> second() async => actions.add('pause second');
    focus.registerVideoPauser(second);
    final latest = focus.claimForPlayback(second);
    paused.complete();
    expect(await first, isFalse);
    expect(await latest, isTrue);
    await focus.finishPlayback(second);
    expect(actions, ['pause music', 'resume']);
  });

  test(
    'replacing an active player waits for its teardown exactly once',
    () async {
      final started = Completer<void>();
      final closed = Completer<void>();
      Future<void> previous() async {
        actions.add('close previous');
        started.complete();
        await closed.future;
      }

      focus.registerMusicPauser(previous);
      await focus.claimForMusic();
      actions.clear();
      focus.registerMusicPauser(() async => actions.add('pause replacement'));
      final claim = focus.claimForMusic();
      await started.future;
      focus.unregisterMusicPauser(previous);
      expect(actions, ['close previous']);
      closed.complete();
      await claim;
      expect(focus.activeOwner, MediaAudioOwner.music);
      expect(await focus.claimForPlayback(pauseVideo), isTrue);
      expect(actions, ['close previous', 'pause video', 'pause replacement']);
      focus.cancelMusicResume();
      await focus.finishPlayback(pauseVideo);
    },
  );

  test(
    'a newly registered surface cannot hide the old video from music',
    () async {
      expect(await focus.claimForPlayback(pauseVideo), isTrue);
      focus.registerVideoPauser(() async => actions.add('inactive route'));
      await focus.claimForMusic();
      expect(actions, ['pause music', 'pause video']);
      expect(focus.activeOwner, MediaAudioOwner.music);
    },
  );

  test('a pending note yields its media pause directly to a call', () async {
    final sessions = AudioSessionManager.instance;
    final started = Completer<void>();
    final paused = Completer<void>();
    focus.registerMusicPauser(() async {
      actions.add('pause music');
      started.complete();
      await paused.future;
    });
    final note = sessions.acquire(
      AudioUse.voiceNote,
      onInterrupt: () async => actions.add('pause note'),
      onResume: () async => actions.add('resume note'),
    );
    await started.future;
    final pending = sessions.acquire(AudioUse.call);
    expect(sessions.inCall, isTrue);
    paused.complete();
    final call = (await pending)!;
    addTearDown(call.release);
    expect(await note, isNull);
    expect(call.isActive, isTrue);
    await call.release();
    expect(actions, ['pause music', 'resume']);
  });

  test('an interrupted surface can await its own terminal release', () async {
    final sessions = AudioSessionManager.instance;
    late AudioLease note;
    note = (await sessions.acquire(
      AudioUse.voiceNote,
      onInterrupt: () async {
        actions.add('disconnect');
        await note.release(resume: false);
      },
      onResume: () async => actions.add('resume note'),
    ))!;
    addTearDown(note.release);
    final call = (await sessions
        .acquire(AudioUse.call)
        .timeout(const Duration(seconds: 2)))!;
    addTearDown(call.release);
    expect(note.isActive, isFalse);
    await call.release();
    expect(actions, ['pause music', 'disconnect']);
    expect(focus.activeOwner, MediaAudioOwner.none);
  });

  test(
    'retiring a suspended lease during restore returns focus once',
    () async {
      final sessions = AudioSessionManager.instance;
      late AudioLease note;
      note = (await sessions.acquire(
        AudioUse.voiceNote,
        onInterrupt: () async => actions.add('pause note'),
        onResume: () async {
          actions.add('expired note');
          await note.release();
        },
      ))!;
      addTearDown(note.release);
      final call = (await sessions.acquire(AudioUse.call))!;
      await call.release().timeout(const Duration(seconds: 2));
      expect(note.isActive, isFalse);
      expect(sessions.activeUse, isNull);
      expect(actions, ['pause music', 'pause note', 'expired note', 'resume']);
    },
  );

  test(
    'native World retains its lease until actual exit before accepting calls',
    () async {
      final sessions = AudioSessionManager.instance;
      final started = Completer<void>();
      final closed = Completer<void>();
      final returned = Completer<bool>();
      final world = openNovaWorldWithAudio(
        open: () {
          started.complete();
          return returned.future;
        },
        close: () async => closed.complete(),
      );
      await started.future;
      expect(sessions.activeUse, AudioUse.world);
      await focus.claimForMusic();
      expect(focus.activeOwner, MediaAudioOwner.interrupted);
      final pending = sessions.acquire(AudioUse.call);
      await closed.future;
      expect(sessions.activeUse, AudioUse.world);
      returned.complete(false);
      final call = (await pending)!;
      addTearDown(call.release);
      expect(await world, isFalse);
      expect(sessions.activeUse, AudioUse.call);
      expect(
        await openNovaWorldWithAudio(
          open: () async => fail('World cannot launch during an active call'),
          close: () async => fail('no second game was opened'),
        ),
        isNull,
      );
      await call.release();
      expect(sessions.activeUse, isNull);
      expect(focus.activeOwner, MediaAudioOwner.none);
      expect(actions, ['pause music']);
    },
  );

  test('failed native World launch does not strand the audio owner', () async {
    await expectLater(
      openNovaWorldWithAudio(
        open: () async => throw StateError('activity unavailable'),
        close: () async => fail('a failed launch cannot be closed'),
      ),
      throwsStateError,
    );
    expect(AudioSessionManager.instance.activeUse, isNull);
    expect(focus.activeOwner, MediaAudioOwner.none);
    expect(actions, ['pause music']);
  });
  test('failed music pause denies video and discards resume', () async {
    focus.registerMusicPauser(() async => throw StateError('pause failed'));
    expect(await focus.claimForPlayback(pauseVideo), isFalse);
    await focus.finishPlayback(pauseVideo);
    expect(actions, isEmpty);
    expect(focus.activeOwner, MediaAudioOwner.none);
  });
}
