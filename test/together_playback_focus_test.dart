import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';
import 'package:kumaanime/features/player/player.dart';

import 'nova_player_test.dart' show FakeNovaPlaybackEngine;

void main() {
  test('room playback leaves the suspended video owner and its restore callback intact', () async {
    final prior = FakeNovaPlaybackEngine();
    final video = NovaPlayerController(
      engine: prior,
      orientationService: PipOrientationService(enablePlatformCalls: false),
    );
    addTearDown(() async {
      video.dispose();
      await prior.dispose();
    });
    final lease = (await AudioSessionManager.instance.acquire(AudioUse.call))!;
    addTearDown(lease.release);
    expect(prior.snapshot.value.isPlaying, isFalse);
    final local = FakeNovaPlaybackEngine();
    final room = NovaPlayerController(
      engine: local,
      callLease: lease,
      orientationService: PipOrientationService(enablePlatformCalls: false),
    );
    await Future<void>.delayed(Duration.zero);
    expect(local.snapshot.value.isPlaying, isTrue);
    expect(MediaAudioCoordinator.instance.musicBlocked, isTrue);
    expect(await AudioSessionManager.instance.acquire(AudioUse.call), isNull);
    await local.pause();
    room.dispose();
    await local.dispose();
    expect(prior.playCalls, 0);
    await lease.release();
    expect(prior.playCalls, 1);
    expect(prior.snapshot.value.isPlaying, isTrue);
  });
}
