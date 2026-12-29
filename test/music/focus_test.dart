import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';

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

  test('failed music pause denies video and discards resume', () async {
    focus.registerMusicPauser(() async => throw StateError('pause failed'));
    expect(await focus.claimForPlayback(pauseVideo), isFalse);
    await focus.finishPlayback(pauseVideo);
    expect(actions, isEmpty);
    expect(focus.activeOwner, MediaAudioOwner.none);
  });
}
