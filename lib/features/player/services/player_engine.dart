import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/features/player/models/player_models.dart';

/// Swappable playback engine contract separating the underlying media backend
/// (BetterPlayer/Media3, FVP/libmdk, media_kit, AVPlayer, or a test fake)
/// from Nova's controller business logic and cinematic presentation layer.
abstract class NovaPlaybackEngine {
  /// Emits playback state snapshots (position, duration, buffered, status).
  ValueListenable<NovaPlaybackSnapshot> get snapshot;

  /// Human-readable engine identifier (e.g. `'media3'`, `'fvp'`, `'mock'`).
  String get engineName;

  /// Whether this engine supports native Picture-in-Picture.
  bool get supportsPip;

  /// Loads [source] and prepares playback.
  Future<void> load(NovaMediaSource source);

  Future<void> play();

  Future<void> pause();

  Future<void> seekTo(Duration position);

  Future<void> setSpeed(double speed);

  /// Range `[0.0, 1.0]`.
  Future<void> setVolume(double volume);

  Future<void> setFit(NovaVideoFit fit);

  Future<void> setQuality(NovaQualityOption option);

  Future<void> setPip(bool enabled);

  /// Builds the engine's raw video surface widget without any controls.
  Widget buildVideoSurface(BuildContext context);

  /// Releases native decoders, surfaces, and listeners. Must be idempotent.
  Future<void> dispose();
}
