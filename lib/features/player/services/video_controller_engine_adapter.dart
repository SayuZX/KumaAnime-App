import 'dart:async';
import 'dart:io';

import 'package:kumaanime/core/commons/systemBars.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/features/player/services/player_engine.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';

/// Adapter bridging the existing [VideoController] implementations
/// (`BetterPlayerWrapper` on Android Media3 and `FvpWrapper` on Desktop/iOS)
/// into the swappable [NovaPlaybackEngine] contract.
///
/// Replacing BetterPlayer or FVP with `media_kit` or a custom Media3 plugin
/// only requires providing another [NovaPlaybackEngine] implementation.
class VideoControllerEngineAdapter implements NovaPlaybackEngine {
  VideoControllerEngineAdapter(
    this.controller, {
    this.ownsController = false,
    this.engineName = 'video_controller',
    bool? supportsPip,
  }) : supportsPip = supportsPip ?? Platform.isAndroid {
    if (Platform.isAndroid && this.supportsPip) {
      _pipSubscription = pipChanges.listen((enabled) {
        _isPip = enabled;
        _syncFromController();
      });
    }
    controller.addListener(_syncFromController);
    _syncFromController();
  }

  final VideoController controller;
  final bool ownsController;

  @override
  final String engineName;

  @override
  final bool supportsPip;

  final ValueNotifier<NovaPlaybackSnapshot> _snapshot =
      ValueNotifier<NovaPlaybackSnapshot>(const NovaPlaybackSnapshot());

  bool _disposed = false;
  double _speed = 1.0;
  NovaVideoFit _fit = NovaVideoFit.contain;
  bool _isPip = false;
  StreamSubscription<bool>? _pipSubscription;

  @override
  ValueListenable<NovaPlaybackSnapshot> get snapshot => _snapshot;

  void _syncFromController() {
    if (_disposed) return;
    final initialized = controller.isInitialized ?? false;
    final playing = controller.isPlaying ?? false;
    final buffering = controller.isBuffering ?? false;
    final posMs = controller.position ?? 0;
    final durMs = controller.duration ?? 0;
    final bufSec = controller.buffered ?? 0;
    final vol = (controller.volume ?? _snapshot.value.volume).clamp(0.0, 1.0);

    final NovaPlaybackStatus status;
    if (!initialized) {
      status = _snapshot.value.status == NovaPlaybackStatus.error
          ? NovaPlaybackStatus.error
          : NovaPlaybackStatus.loading;
    } else if (durMs > 0 && posMs >= durMs && !playing && !buffering) {
      status = NovaPlaybackStatus.completed;
    } else if (buffering && playing) {
      status = NovaPlaybackStatus.buffering;
    } else if (playing) {
      status = NovaPlaybackStatus.playing;
    } else {
      status = NovaPlaybackStatus.paused;
    }

    _snapshot.value = _snapshot.value.copyWith(
      status: status,
      position: Duration(milliseconds: posMs < 0 ? 0 : posMs),
      duration: Duration(milliseconds: durMs < 0 ? 0 : durMs),
      buffered: Duration(seconds: bufSec < 0 ? 0 : bufSec),
      speed: _speed,
      volume: vol,
      fit: _fit,
      isInitialized: initialized,
      isPip: _isPip,
      clearError: status != NovaPlaybackStatus.error,
    );
  }

  /// Allows external error events (e.g. BetterPlayer exception callbacks)
  /// to surface through the unified engine snapshot.
  void reportError(String message) {
    if (_disposed) return;
    _snapshot.value = _snapshot.value.copyWith(
      status: NovaPlaybackStatus.error,
      errorMessage: message,
    );
  }

  @override
  Future<void> load(NovaMediaSource source) async {
    if (_disposed) return;
    _snapshot.value = _snapshot.value.copyWith(
      status: NovaPlaybackStatus.loading,
      isInitialized: false,
      position: Duration.zero,
      duration: Duration.zero,
      buffered: Duration.zero,
      clearError: true,
    );
    try {
      await controller.initiateVideo(
        source.url,
        headers: source.headers.isEmpty ? null : source.headers,
        offline: source.offline,
      );
      _syncFromController();
    } catch (error) {
      reportError(error.toString());
      rethrow;
    }
  }

  @override
  Future<void> play() async {
    if (_disposed) return;
    await controller.play();
    _syncFromController();
  }

  @override
  Future<void> pause() async {
    if (_disposed) return;
    await controller.pause();
    _syncFromController();
  }

  @override
  Future<void> seekTo(Duration position) async {
    if (_disposed) return;
    final clamped = position < Duration.zero ? Duration.zero : position;
    await controller.seekTo(clamped);
    _syncFromController();
  }

  @override
  Future<void> setSpeed(double speed) async {
    if (_disposed) return;
    _speed = speed.clamp(0.25, 10.0);
    await controller.setSpeed(_speed);
    _syncFromController();
  }

  @override
  Future<void> setVolume(double volume) async {
    if (_disposed) return;
    final clamped = volume.clamp(0.0, 1.0);
    await controller.setVolume(clamped);
    _syncFromController();
  }

  @override
  Future<void> setFit(NovaVideoFit fit) async {
    if (_disposed) return;
    _fit = fit;
    controller.setFit(fit.boxFit);
    _snapshot.value = _snapshot.value.copyWith(fit: fit);
  }

  @override
  Future<void> setQuality(NovaQualityOption option) async {
    if (_disposed) return;
    final resolution = (option.width != null && option.height != null)
        ? '${option.width}x${option.height}'
        : '';
    await controller.setQuality(
      QualityStream(
        url: option.url ?? controller.activeMediaUrl ?? '',
        quality: option.label,
        resolution: resolution,
        bandwidth: option.bitrate ?? 0,
      ),
    );
  }

  @override
  Future<void> setPip(bool enabled) async {
    if (_disposed) return;
    if (Platform.isAndroid) {
      if (enabled && !await enterPip()) {
        throw UnsupportedError('Picture-in-Picture unavailable');
      }
      return;
    }
    await controller.setPip(enabled);
    if (_disposed) return;
    _isPip = enabled;
    _syncFromController();
  }

  @override
  Widget buildVideoSurface(BuildContext context) {
    return RepaintBoundary(
      child: Center(child: controller.getWidget()),
    );
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    controller.removeListener(_syncFromController);
    await _pipSubscription?.cancel();
    if (ownsController) {
      controller.dispose();
    }
    _snapshot.dispose();
  }
}
