import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';

import 'preset.dart';

enum SpatialSource {
  none,
  demo,
  localAudio,
  localVideo,
  youtube,
  world,
  unsupported,
}

enum SpatialAudioStatus {
  active,
  inactive,
  initializing,
  unsupportedDevice,
  unsupportedSource,
  unavailable,
}

class SpatialAudioCapabilities {
  const SpatialAudioCapabilities({
    this.available = false,
    this.device = '',
    this.route = 'unknown',
    this.systemSpatial = false,
    this.rate = 0,
    this.channels = 0,
    this.underruns = 0,
  });
  final bool available, systemSpatial;
  final String device, route;
  final int rate, channels, underruns;
}

class SpatialAudioNativeBridge {
  static const channel = MethodChannel('app.kumaanime/spatial');

  void listen(Future<void> Function(MethodCall)? listener) =>
      channel.setMethodCallHandler(listener);

  Future<Map<String, dynamic>> status() async =>
      await channel
          .invokeMapMethod<String, dynamic>('status')
          .timeout(const Duration(seconds: 2)) ??
      const {};

  Future<void> configure(SpatialSettings settings) => channel
      .invokeMethod<void>('configure', settings.values)
      .timeout(const Duration(seconds: 2));

  Future<void> play(int id, SpatialSource source, String path) => channel
      .invokeMethod<void>('play', {
        'id': id,
        'source': source.name,
        'path': path,
      })
      .timeout(const Duration(seconds: 6));

  Future<void> stop() =>
      channel.invokeMethod<void>('stop').timeout(const Duration(seconds: 3));
}

/// Resolve the actual owner before consulting any cached native playback report.
/// A system spatializer capability does not establish that a frame was rendered.
class SpatialAudioEngine {
  Map<String, dynamic> _report = const {};
  SpatialAudioCapabilities capabilities = const SpatialAudioCapabilities();
  bool unavailable = false;
  bool ready = false;
  bool get wet => _report['processing'] == true && playing;
  bool get playing => _report['playing'] == true;
  bool get failed => unavailable || _report['failed'] == true;
  bool get unsupported => _report['unsupported'] == true;
  int get session => _report['session'] as int? ?? 0;
  String get deviceKey => _report['deviceKey'] as String? ?? 'default';
  SpatialSource get nativeSource => switch (_report['source']) {
    'localAudio' => SpatialSource.localAudio,
    'localVideo' => SpatialSource.localVideo,
    'demo' => SpatialSource.demo,
    'unsupported' => SpatialSource.unsupported,
    _ => SpatialSource.none,
  };

  bool accept(Map<String, dynamic> report) {
    if (ready && !unavailable && mapEquals(report, _report)) return false;
    _report = report;
    ready = true;
    unavailable = false;
    capabilities = SpatialAudioCapabilities(
      available: report['available'] == true,
      device: report['device'] as String? ?? '',
      route: report['route'] as String? ?? 'unknown',
      systemSpatial: report['systemSpatial'] == true,
      rate: report['rate'] as int? ?? 0,
      channels: report['channels'] as int? ?? 0,
      underruns: report['underruns'] as int? ?? 0,
    );
    return true;
  }

  SpatialSource resolve(SpatialSource? preview) {
    final temporary = AudioSessionManager.instance.activeUse;
    if (temporary == AudioUse.world) return SpatialSource.world;
    if (temporary != null && temporary != AudioUse.music)
      return SpatialSource.unsupported;
    if (preview != null) return preview;
    final owner = MediaAudioCoordinator.instance.activeOwner;
    if (owner == MediaAudioOwner.music) {
      return nativeSource == SpatialSource.localAudio
          ? SpatialSource.localAudio
          : SpatialSource.youtube;
    }
    if (owner == MediaAudioOwner.interrupted) return SpatialSource.unsupported;
    if (nativeSource == SpatialSource.localVideo)
      return SpatialSource.localVideo;
    if (owner == MediaAudioOwner.video ||
        nativeSource == SpatialSource.unsupported) {
      return SpatialSource.unsupported;
    }
    return SpatialSource.none;
  }

  SpatialAudioStatus evaluate(
    SpatialSource source, {
    required bool enabled,
    required bool pending,
  }) {
    if (!ready) return SpatialAudioStatus.initializing;
    if (source == SpatialSource.youtube ||
        source == SpatialSource.unsupported) {
      return SpatialAudioStatus.unsupportedSource;
    }
    if (unavailable || _report['loadFailed'] == true)
      return SpatialAudioStatus.unavailable;
    if (!capabilities.available) return SpatialAudioStatus.unsupportedDevice;
    if (!enabled ||
        source == SpatialSource.none ||
        source == SpatialSource.world) {
      return SpatialAudioStatus.inactive;
    }
    if (pending) return SpatialAudioStatus.initializing;
    if (nativeSource != source) return SpatialAudioStatus.inactive;
    if (failed) return SpatialAudioStatus.unavailable;
    if (unsupported) return SpatialAudioStatus.unsupportedSource;
    if (!playing) return SpatialAudioStatus.inactive;
    if (capabilities.channels != 2 ||
        capabilities.rate < 32000 ||
        capabilities.rate > 96000) {
      return SpatialAudioStatus.unsupportedSource;
    }
    return wet ? SpatialAudioStatus.active : SpatialAudioStatus.unavailable;
  }
}
