import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/spatial/spatial_audio.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';

class _Bridge extends SpatialAudioNativeBridge {
  Future<void> Function(MethodCall)? event;
  final applied = <SpatialSettings>[];
  int starts = 0, stops = 0, id = -1;
  String? path;
  Completer<void>? gate;
  Object? error;
  final report = <String, dynamic>{
    'available': true,
    'route': 'wired',
    'source': 'none',
  };
  @override
  void listen(Future<void> Function(MethodCall)? listener) => event = listener;
  @override
  Future<void> configure(SpatialSettings settings) async {
    if (error != null) throw error!;
    applied.add(settings);
    await gate?.future;
  }

  @override
  Future<Map<String, dynamic>> status() async => Map.of(report);
  @override
  Future<void> play(int request, SpatialSource source, String file) async {
    id = request;
    path = file;
    starts++;
    report.addAll({
      'source': source.name,
      'playing': true,
      'channels': 2,
      'rate': 48000,
    });
  }

  @override
  Future<void> stop() async {
    stops++;
    report.addAll({'source': 'none', 'playing': false, 'processing': false});
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final sessions = AudioSessionManager.instance;
  final media = MediaAudioCoordinator.instance;
  late Directory temp;
  late _Bridge bridge;
  late SpatialAudioService service;
  late Box box;
  Future<void> settle() => Future<void>.delayed(Duration.zero);
  setUp(() async {
    temp = await Directory.systemTemp.createTemp('nova-spatial-test-');
    box = await Hive.openBox(HiveBox.kumaanime.boxName, path: temp.path);
    bridge = _Bridge();
    service = SpatialAudioService.withBridge(bridge);
  });
  tearDown(() async {
    await service.stopPreview();
    service.dispose();
    await settle();
    await box.close();
    await temp.delete(recursive: true);
    media.release(media.activeOwner);
  });

  test('a preset or OS capability alone never establishes Active, even after a route change', () async {
    expect(service.status, SpatialAudioStatus.initializing);
    await service.init();
    service.select(SpatialAudioPreset.music);
    bridge.report.addAll({
      'systemSpatial': true,
      'route': 'bluetooth',
      'device': 'Headset',
    });
    await settle();
    expect(service.status, SpatialAudioStatus.inactive);
    expect(service.capabilities.device, 'Headset');
    bridge.report.addAll({
      'source': 'localVideo',
      'playing': true,
      'processing': false,
      'rate': 44100,
      'channels': 2,
    });
    await service.refresh();
    expect(service.status, SpatialAudioStatus.unavailable);
    bridge.report['processing'] = true;
    await service.refresh();
    expect(service.status, SpatialAudioStatus.active);
    bridge.report.addAll({
      'route': 'speaker',
      'device': 'Phone',
      'playing': false,
    });
    await bridge.event!(const MethodCall('changed'));
    expect(service.capabilities.route, 'speaker');
    expect(service.status, SpatialAudioStatus.inactive);
    bridge.report.addAll({'route': 'wired', 'playing': true, 'rate': 48000});
    await service.refresh();
    expect(service.capabilities.rate, 48000);
    expect(service.status, SpatialAudioStatus.active);
    for (final format in [(22050, 2), (48000, 1), (96000, 6), (192000, 2)]) {
      bridge.report.addAll({'rate': format.$1, 'channels': format.$2});
      await service.refresh();
      expect(service.status, SpatialAudioStatus.unsupportedSource);
    }
    bridge.report.addAll({
      'rate': 48000,
      'channels': 2,
      'failed': true,
      'underruns': 3,
    });
    await service.refresh();
    expect(service.status, SpatialAudioStatus.unavailable);
    expect(service.capabilities.underruns, 3);
    service.reset();
    expect(service.status, SpatialAudioStatus.inactive);
  });

  test('newest slider wins, invalid values cannot enter the callback, custom survives restart', () async {
    await service.init();
    for (final preset in SpatialAudioPreset.values) {
      service.select(preset);
      await settle();
      expect(bridge.applied.last.values, preset.settings.values);
    }
    expect(bridge.applied.map((s) => s.values.join(',')).toSet().length, 8);
    bridge.gate = Completer<void>();
    service.select(SpatialAudioPreset.cinema);
    service.change(SpatialParameter.angle, 720);
    service.change(SpatialParameter.reverb, 10);
    service.change(SpatialParameter.gain, -5);
    service.change(SpatialParameter.gain, double.nan);
    bridge.gate!.complete();
    await settle();
    expect(bridge.applied.last[SpatialParameter.angle], 75);
    expect(bridge.applied.last[SpatialParameter.reverb], .35);
    expect(bridge.applied.last[SpatialParameter.gain], -5);
    final custom = bridge.applied.last.values;
    service.select(SpatialAudioPreset.off);
    await Future<void>.delayed(const Duration(milliseconds: 310));
    await box.flush();
    service.dispose();
    service = SpatialAudioService.withBridge(bridge);
    await service.init();
    expect(bridge.applied.last.enabled, isFalse);
    service.select(SpatialAudioPreset.custom);
    await settle();
    expect(bridge.applied.last.values, custom);
    service.reset();
    service.select(SpatialAudioPreset.custom);
    expect(service.settings[SpatialParameter.gain], 0);
  });

  test('synthetic demonstration is stereo PCM, A/B does not restart or leave files', () async {
    await service.init();
    service.select(SpatialAudioPreset.studio);
    await service.startDemo();
    final file = File(bridge.path!);
    final pcm = ByteData.sublistView(await file.readAsBytes());
    expect(pcm.getUint16(20, Endian.little), 1);
    expect(pcm.getUint16(22, Endian.little), 2);
    expect(pcm.getUint32(24, Endian.little), 48000);
    int left = 0, right = 0;
    for (var offset = 44; offset < 44 + 48000; offset += 4) {
      left += pcm.getInt16(offset, Endian.little).abs();
      right += pcm.getInt16(offset + 2, Endian.little).abs();
    }
    expect(left, greaterThan(10 * right));
    service.compareOriginal(true);
    await settle();
    expect(bridge.applied.last.enabled, isFalse);
    service.compareOriginal(false);
    await settle();
    expect(
      bridge.applied.last.values,
      SpatialAudioPreset.studio.settings.values,
    );
    expect(bridge.starts, 1);
    await service.stopPreview();
    expect(await file.exists(), isFalse);
    expect(sessions.activeUse, isNull);
  });

  test('the native music route reports active only when stereo processing is live', () async {
    await service.init();
    service.select(SpatialAudioPreset.music);
    await settle();
    await media.claimForMusic();
    addTearDown(() => media.release(MediaAudioOwner.music));
    bridge.report.addAll({
      'source': 'localAudio', 'playing': true, 'processing': true,
      'rate': 48000, 'channels': 2,
    });
    await service.refresh();
    expect(service.source, SpatialSource.localAudio);
    expect(service.status, SpatialAudioStatus.active);
    bridge.report['playing'] = false;
    await service.refresh();
    expect(service.status, SpatialAudioStatus.inactive);
  });

  test(
    'YouTube, streams, playlist and unsupported media never start a preview',
    () async {
      await service.init();
      service.select(SpatialAudioPreset.natural);
      bridge.report.addAll({
        'source': 'localVideo',
        'systemSpatial': true,
        'playing': true,
        'processing': true,
        'rate': 48000,
        'channels': 2,
      });
      await media.claimForMusic();
      await service.refresh();
      expect(service.source, SpatialSource.youtube);
      expect(service.status, SpatialAudioStatus.unsupportedSource);
      for (final url in [
        'https://youtube.com/watch?v=track',
        'https://host/sound.wav',
        '/tmp/video.m3u8',
        '//server/file.mp3',
        'song.mp3',
      ]) {
        await service.playLocal(url);
      }
      expect(bridge.starts, 0);
      expect(media.activeOwner, MediaAudioOwner.music);
      media.release(MediaAudioOwner.music);
      bridge.report['source'] = 'unsupported';
      await service.refresh();
      expect(service.status, SpatialAudioStatus.unsupportedSource);
    },
  );

  for (final interruption in [
    AudioUse.call,
    AudioUse.voiceNote,
    AudioUse.recording,
    AudioUse.world,
  ]) {
    test(
      'a ${interruption.name} interruption retires the preview, never resumes it or a stale track',
      () async {
        await service.init();
        service.select(SpatialAudioPreset.gaming);
        await service.playLocal('/local/first.wav');
        final first = bridge.id;
        final lease = await sessions.acquire(
          interruption,
          onInterrupt: () async {},
        );
        expect(lease?.isActive, true);
        expect(bridge.stops, 1);
        expect(service.previewing, false);
        expect(service.status, isNot(SpatialAudioStatus.active));
        await service.playLocal('/local/blocked.wav');
        expect(service.error, 'focus');
        await lease!.release();
        expect(bridge.starts, 1);
        await service.playLocal('/local/next.wav');
        await bridge.event!(MethodCall('ended', {'id': first, 'error': false}));
        expect(service.previewing, true);
        await bridge.event!(
          MethodCall('ended', {'id': bridge.id, 'error': true}),
        );
        expect(service.previewing, false);
        expect(service.error, 'playback');
        expect(sessions.activeUse, isNull);
      },
    );
  }

  test('background stops the preview and a late initialization cannot resurrect it', () async {
    bridge.gate = Completer<void>();
    final pending = service.playLocal('/local/first.wav');
    await service.stopPreview();
    bridge.gate!.complete();
    await pending;
    expect(bridge.starts, 0);
    await service.playLocal('/local/next.wav');
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle();
    expect(service.previewing, false);
    expect(bridge.stops, 1);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(bridge.starts, 1);
  });

  test(
    'missing plugin and failed native loading cannot block other media',
    () async {
      bridge.error = MissingPluginException();
      await service.init();
      expect(service.status, SpatialAudioStatus.unsupportedDevice);
      service.dispose();
      bridge.error = null;
      bridge.report.addAll({'available': false, 'loadFailed': true});
      service = SpatialAudioService.withBridge(bridge);
      await service.init();
      expect(service.status, SpatialAudioStatus.unavailable);
      await service.startDemo();
      expect(bridge.starts, 0);
      expect(sessions.activeUse, isNull);
      await media.claimForMusic();
      expect(media.activeOwner, MediaAudioOwner.music);
    },
  );
}
