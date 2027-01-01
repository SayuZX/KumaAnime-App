import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/audio/fx/androidFxChannel.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';

class _Player extends Fake implements VideoController {
  @override
  void applyAudioFx(AudioFxSettings settings) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('kumaanime.app/audiofx');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  Future<void> nativeStatus(Map<String, Object?> status) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      channel.name,
      const StandardMethodCodec()
          .encodeMethodCall(MethodCall('onFxStatusChanged', status)),
      (_) => done.complete(),
    );
    await done.future;
  }

  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
  });
  tearDown(() async {
    await AndroidFxChannel.detach();
    messenger.setMockMethodCallHandler(channel, null);
    debugDefaultTargetPlatformOverride = null;
  });

  test(
      'late native readiness updates controls; stale completion cannot revive detached effects',
      () async {
    final pending = Completer<Map<String, Object?>>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'attach') return true;
      if (call.method == 'applyFx') return pending.future;
      return null;
    });
    final service = AudioFxService.instance;
    final player = _Player();
    service.attachPlayer(player);
    await AndroidFxChannel.attach(7);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(service.supportsEffect('equalizer'), isFalse);
    await nativeStatus(
        {'sessionId': 7, 'mode': 'legacy', 'equalizer': true, 'preamp': false});
    expect(service.supportsEffect('equalizer'), isTrue);
    expect(service.supportsEffect('preamp'), isFalse);
    final applying = AndroidFxChannel.applyFx(
        AudioFxSettings.defaults.copyWith(enabled: true));
    await AndroidFxChannel.detach();
    pending.complete({'sessionId': 7, 'mode': 'dynamics', 'equalizer': true});
    await applying;
    await nativeStatus({'sessionId': 7, 'mode': 'dynamics', 'equalizer': true});
    expect(service.supportsEffect('equalizer'), isFalse);
    expect(service.engineMode, 'idle');
    service.detachPlayer(player);
  });

  test('tearing down a video cannot detach the active music equalizer', () async {
    final commands = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      commands.add(call.method);
      if (call.method == 'attach') return true;
      if (call.method == 'applyFx') return {'sessionId': 23, 'mode': 'dynamics', 'equalizer': true};
      return null;
    });
    final fx = AudioFxService.instance;
    final owner = Object();
    addTearDown(() => fx.detachMusic(owner));
    await fx.attachMusic(owner, 23);
    await pumpEventQueue();
    await AndroidFxChannel.detach();
    expect(await AndroidFxChannel.attach(7), isFalse);
    expect(fx.supportsEffect('equalizer'), isTrue);
    expect(commands, ['attach', 'applyFx']);
    fx.detachMusic(owner);
    await pumpEventQueue();
    expect(commands.last, 'detach');
    expect(await AndroidFxChannel.attach(7), isTrue);
  });

  test('player PCM status exposes decoded format capabilities', () {
    final service = AudioFxService.instance;
    final player = _Player();
    service.attachPlayer(player);

    AndroidFxChannel.publishPlayerStatus({
      'mode': 'pcm',
      'available': true,
      'equalizer': true,
      'preamp': true,
      'dialogue': true,
      'virtualizer': false,
      'sampleRate': 48000,
      'channels': 1,
    });

    expect(service.engineMode, 'pcm');
    expect(service.supportsEffect('equalizer'), isTrue);
    expect(service.supportsEffect('preamp'), isTrue);
    expect(service.supportsEffect('dialogue'), isTrue);
    expect(service.supportsEffect('virtualizer'), isFalse);
    service.detachPlayer(player);
  });
}
