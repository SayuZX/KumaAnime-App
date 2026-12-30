import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';

import 'demo.dart';
import 'engine.dart';

class AudioSessionCoordinator {
  AudioSessionCoordinator(this.bridge, this.onChange);
  final SpatialAudioNativeBridge bridge;
  final void Function(String? error) onChange;
  int _revision = 0;
  bool _starting = false;
  bool _playing = false;
  AudioLease? _lease;
  File? _demo;
  Future<void>? _stopping;
  SpatialSource? source;
  bool get busy => _starting || _stopping != null;
  bool get playing => _playing;

  Future<void> start(String? path) async {
    if (busy || _playing) return;
    final id = ++_revision;
    _starting = true;
    source = path == null ? SpatialSource.demo : SpatialSource.localAudio;
    onChange(null);
    String? error;
    try {
      if (path == null) {
        final file = await createSpatialDemo();
        if (_revision != id) {
          await _remove(file);
          return;
        }
        _demo = file;
        path = file.path;
      }
      final lease = await AudioSessionManager.instance.acquire(
        AudioUse.music,
        onInterrupt: () => stop(),
      );
      if (_revision != id || lease == null || !lease.isActive) {
        await lease?.release();
        if (id == _revision) error = 'focus';
        return;
      }
      _lease = lease;
      // A stop arriving while play is in flight is ordered after it on the same channel.
      await bridge.play(id, source!, path);
      if (_revision == id && lease.isActive) _playing = true;
    } on PlatformException catch (e) {
      error = e.code == 'focus' ? 'focus' : 'playback';
    } on MissingPluginException {
      error = 'unavailable';
    } on TimeoutException {
      error = 'unavailable';
    } on IOException {
      error = 'playback';
    } finally {
      _starting = false;
      if (id == _revision && !_playing) {
        await stop(error: error);
      } else {
        onChange(null);
      }
    }
  }

  Future<void> ended(int id, bool failed) async {
    if (id == _revision)
      await stop(ended: true, error: failed ? 'playback' : null);
  }

  Future<void> stop({bool ended = false, String? error, bool resume = true}) {
    if (_stopping != null) return _stopping!;
    if (source == null) return Future.value();
    ++_revision;
    final lease = _lease;
    final demo = _demo;
    _playing = false;
    _demo = null;
    _lease = null;
    source = null;
    return _stopping = Future.microtask(() async {
      try {
        if (lease != null && !ended) await bridge.stop();
      } on PlatformException {
        error = 'unavailable';
      } on MissingPluginException {
        error = 'unavailable';
      } on TimeoutException {
        error = 'unavailable';
      } finally {
        await lease?.release(
          resume: resume && error != 'unavailable' && error != 'focus',
        );
        if (demo != null) await _remove(demo);
        _stopping = null;
        onChange(error);
      }
    });
  }

  Future<void> _remove(File owned) async {
    try {
      await owned.parent.delete(recursive: true);
    } on FileSystemException {
      // The OS may already have evicted this private temporary directory.
    }
  }
}
