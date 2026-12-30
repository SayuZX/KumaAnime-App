import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';

void main() {
  final sessions = AudioSessionManager.instance;
  final media = MediaAudioCoordinator.instance;
  late List<String> changes;
  late List<AudioLease> leases;

  Future<AudioLease> claim(AudioUse use) async {
    final lease = await sessions.acquire(
      use,
      onInterrupt: () async => changes.add('pause ${use.name}'),
      onResume: () async => changes.add('resume ${use.name}'),
    );
    leases.add(lease!);
    return lease;
  }

  setUp(() {
    changes = [];
    leases = [];
    media.registerMusicPauser(() async => changes.add('pause music'));
    media.registerMusicResume(
      () => () async {
        changes.add('resume music');
        await media.claimForMusic();
      },
    );
  });

  tearDown(() async {
    for (final lease in leases.reversed) {
      await lease.release();
    }
    media.registerMusicPauser(null);
    media.registerMusicResume(null);
    media.registerVideoPauser(null);
    media.release(media.activeOwner);
  });

  test(
    'call takeover is exclusive while a native pause is still pending',
    () async {
      final started = Completer<void>();
      final paused = Completer<void>();
      media.registerMusicPauser(() async {
        started.complete();
        await paused.future;
      });
      final pending = claim(AudioUse.call);
      await started.future;
      expect(await sessions.acquire(AudioUse.call), isNull);
      expect(
        await sessions.acquire(AudioUse.voiceNote, onInterrupt: () async {}),
        isNull,
      );
      expect(media.musicBlocked, isTrue);
      paused.complete();
      final lease = await pending;
      await media.claimForMusic();
      expect(media.activeOwner, MediaAudioOwner.interrupted);
      await lease.release();
      expect(lease.isActive, isFalse);
      expect(media.activeOwner, MediaAudioOwner.music);
    },
  );

  test('detaching a restored player never calls it again on the next call', () async {
    await (await claim(AudioUse.call)).release();
    expect(media.activeOwner, MediaAudioOwner.music);
    media.registerMusicPauser(null);
    expect(media.activeOwner, MediaAudioOwner.none);
    media.registerMusicPauser(() async => changes.add('pause new player'));
    await (await claim(AudioUse.call)).release();
    expect(changes, ['pause music', 'resume music', 'pause new player']);
    expect(media.activeOwner, MediaAudioOwner.none);
  });

  test(
    'call resumes the suspended note before returning focus to music',
    () async {
      final voice = await claim(AudioUse.voiceNote);
      final call = await claim(AudioUse.call);
      expect(voice.isActive, isFalse);
      expect(changes, ['pause music', 'pause voiceNote']);
      await call.release();
      expect(changes.last, 'resume voiceNote');
      expect(voice.isActive, isTrue);
      await voice.release();
      await call.release();
      expect(changes, [
        'pause music',
        'pause voiceNote',
        'resume voiceNote',
        'resume music',
      ]);
    },
  );

  test('discard during a call cannot revive a voice note or a manually paused track', () async {
    final voice = await claim(AudioUse.voiceNote);
    final call = await claim(AudioUse.call);
    await voice.release();
    media.cancelMusicResume();
    await call.release();
    expect(changes, ['pause music', 'pause voiceNote']);
    expect(sessions.activeUse, isNull);
  });

  test(
    'never reopens a microphone after the call, even with a resume callback',
    () async {
      final capture = await claim(AudioUse.recording);
      final call = await claim(AudioUse.call);
      await call.release();
      expect(capture.isActive, isFalse);
      expect(changes, ['pause music', 'pause recording', 'resume music']);
    },
  );

  test(
    'disconnect suppresses every pending resume in a nested stack',
    () async {
      final video = await claim(AudioUse.video);
      final note = await claim(AudioUse.voiceNote);
      await note.release(resume: false);
      expect(changes, ['pause music', 'pause video']);
      expect(video.isActive, isFalse);
      expect(media.activeOwner, MediaAudioOwner.none);
    },
  );

  test('failed native pause leaves the current owner intact', () async {
    final note = await sessions.acquire(
      AudioUse.voiceNote,
      onInterrupt: () async => throw StateError('Could not pause'),
    );
    leases.add(note!);
    expect(await sessions.acquire(AudioUse.call), isNull);
    expect(note.isActive, isTrue);
    expect(sessions.inCall, isFalse);
    await note.release();
    expect(changes, ['pause music', 'resume music']);
  });

  test('a call interrupts World, but leaving World and pausing music cancel both restores', () async {
    final world = await claim(AudioUse.world);
    final call = await claim(AudioUse.call);
    expect(changes, ['pause music', 'pause world']);
    await world.release();
    media.cancelMusicResume();
    await call.release();
    expect(changes, ['pause music', 'pause world']);
    expect(sessions.activeUse, isNull);
    expect(media.musicBlocked, isFalse);
  });

  test(
    'a manual pause while the call is taking focus prevents a late resume',
    () async {
      final nativePause = Completer<void>();
      final started = Completer<void>();
      media.registerMusicPauser(() async {
        started.complete();
        await nativePause.future;
      });
      final pending = claim(AudioUse.call);
      await started.future;
      media.cancelMusicResume();
      nativePause.complete();
      await (await pending).release();
      expect(changes, isEmpty);
      expect(media.activeOwner, MediaAudioOwner.none);
    },
  );

  test(
    'Watch closing during a call defers its original interrupted track',
    () async {
      Future<void> watch() async => changes.add('pause watch');
      media.registerVideoPauser(
        watch,
        capture: () =>
            () async => changes.add('resume watch'),
      );
      expect(await media.claimForPlayback(watch), isTrue);
      final call = await claim(AudioUse.call);
      expect(await media.claimForPlayback(watch), isFalse);
      media.unregisterVideoPauser(watch);
      await media.finishPlayback(watch);
      expect(changes, ['pause music', 'pause watch']);
      await call.release();
      expect(changes.last, 'resume music');
    },
  );

  test(
    'Watch remains the owner after a short voice interruption until exit',
    () async {
      Future<void> watch() async => changes.add('pause watch');
      media.registerVideoPauser(
        watch,
        capture: () =>
            () async => changes.add('resume watch'),
      );
      await media.claimForPlayback(watch);
      final note = await claim(AudioUse.voiceNote);
      await note.release();
      expect(changes, ['pause music', 'pause watch', 'resume watch']);
      expect(media.activeOwner, MediaAudioOwner.video);
      media.unregisterVideoPauser(watch);
      await media.finishPlayback(watch);
      expect(changes.last, 'resume music');
    },
  );
}
