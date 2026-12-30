import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/music/services/media_audio_coordinator.dart';

enum AudioUse { music, video, world, voiceNote, recording, call }

typedef _Action = Future<void> Function();

/// Temporary owners are stacked above the persistent Music/Watch transport.
/// Releasing a suspended lease cancels its resume without touching the owner.
final class AudioLease {
  AudioLease._(this._manager, this.use, this._interrupt, this._resume);

  final AudioSessionManager _manager;
  final AudioUse use;
  final _Action? _interrupt;
  final _Action? _resume;
  Future<void>? _release;
  bool _closed = false;
  bool _inCallback = false;

  bool get isActive => !_closed && identical(_manager._current, this);

  Future<void> release({bool resume = true}) {
    _closed = true;
    return _release ??= _manager._release(this, resume: resume);
  }
}

final class AudioSessionManager {
  AudioSessionManager._();

  static final instance = AudioSessionManager._();
  final _media = MediaAudioCoordinator.instance;
  final _owners = <AudioLease>[];
  Future<void>? _serial;
  bool _callPending = false;
  bool _pausedForCall = false;
  bool _restoreMedia = true;
  int _callRevision = 0;

  AudioLease? get _current => _owners.lastOrNull;
  AudioUse? get activeUse => _current?.use;
  bool get inCall => _callPending || activeUse == AudioUse.call;
  int get callRevision => _callRevision;

  Future<T> _run<T>(Future<T> Function() work) async {
    final previous = _serial;
    final done = Completer<void>();
    _serial = done.future;
    try {
      if (previous != null) await previous;
      return await work();
    } finally {
      if (identical(_serial, done.future)) _serial = null;
      done.complete();
    }
  }

  /// An interrupt callback must silence the engine before returning. It can
  /// release its own lease, but must not await a new acquisition.
  Future<AudioLease?> acquire(
    AudioUse use, {
    _Action? onInterrupt,
    _Action? onResume,
    bool resumeMedia = true,
  }) {
    if (inCall || (use != AudioUse.call && onInterrupt == null)) {
      return Future.value();
    }
    if (use == AudioUse.call) {
      _callPending = true;
      _callRevision++;
    }
    return _run(() async {
      try {
        if (_callPending && use != AudioUse.call) return null;
        final previous = _current;
        if (_pausedForCall) {
          _pausedForCall = false;
        } else if (previous == null) {
          if (!await _media.interruptPlayback()) return null;
          _restoreMedia = true;
        } else {
          if (previous.use.index >= use.index) return null;
          previous._inCallback = true;
          try {
            await previous._interrupt!();
          } catch (error) {
            debugPrint('Audio interruption failed: ${error.runtimeType}');
            if (previous._closed) {
              _owners.removeLast();
              await _restore();
            }
            return null;
          } finally {
            previous._inCallback = false;
          }
          if (previous._closed ||
              previous.use == AudioUse.recording ||
              previous._resume == null) {
            previous._closed = true;
            _owners.removeLast();
          }
        }
        if (_callPending && use != AudioUse.call) {
          // The call can use this pause directly. Never grant an intermediate
          // lease to a transport that has not even started yet.
          _pausedForCall = true;
          return null;
        }
        // A native surface may be discarded during a higher-priority claim,
        // before its own release can reach this queue. Keep its exit policy.
        if (!resumeMedia) _restoreMedia = false;
        final lease = AudioLease._(this, use, onInterrupt, onResume);
        _owners.add(lease);
        return lease;
      } finally {
        if (use == AudioUse.call) _callPending = false;
      }
    });
  }

  Future<void> _release(AudioLease lease, {required bool resume}) {
    if (!_owners.contains(lease)) return Future.value();
    if (!resume) _restoreMedia = false;
    // The callback already owns the queue. Let it retire the lease on return
    // rather than making it await itself.
    if (lease._inCallback) return Future.value();
    if (!identical(lease, _current)) {
      _owners.remove(lease);
      return Future.value();
    }
    return _run(() async {
      final wasCurrent = identical(lease, _current);
      if (!_owners.remove(lease) || !wasCurrent) return;
      if (_callPending) {
        _pausedForCall = true;
        return;
      }
      await _restore();
    });
  }

  Future<void> _restore() async {
    while (_owners.isNotEmpty) {
      final prior = _current!;
      if (!prior._closed && _restoreMedia) {
        prior._inCallback = true;
        try {
          await prior._resume!();
          if (!prior._closed) return;
        } catch (error) {
          debugPrint('Audio restore failed: ${error.runtimeType}');
        } finally {
          prior._inCallback = false;
        }
      }
      prior._closed = true;
      _owners.removeLast();
    }
    try {
      await _media.restorePlayback(resume: _restoreMedia);
    } catch (error) {
      debugPrint('Media restore failed: ${error.runtimeType}');
    }
  }
}
