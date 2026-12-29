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
  Future<void> _serial = Future.value();
  bool _callPending = false;
  bool _restoreMedia = true;
  int _callRevision = 0;

  AudioLease? get _current => _owners.lastOrNull;
  AudioUse? get activeUse => _current?.use;
  bool get inCall => _callPending || activeUse == AudioUse.call;
  int get callRevision => _callRevision;

  Future<T> _run<T>(Future<T> Function() work) {
    final operation = _serial.then((_) => work());
    _serial = operation.then<void>((_) {}, onError: (Object _) {});
    return operation;
  }

  /// An interrupt callback must silence the engine before returning; it must
  /// not wait for another lease operation. Capture never resumes implicitly.
  Future<AudioLease?> acquire(
    AudioUse use, {
    _Action? onInterrupt,
    _Action? onResume,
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
        if (previous == null) {
          if (!await _media.interruptPlayback()) return null;
          _restoreMedia = true;
        } else {
          if (previous.use.index >= use.index) return null;
          try {
            await previous._interrupt!();
          } catch (error) {
            debugPrint('Audio interruption failed: ${error.runtimeType}');
            return null;
          }
          if (previous.use == AudioUse.recording || previous._resume == null) {
            previous._closed = true;
            _owners.removeLast();
          }
        }
        final lease = AudioLease._(this, use, onInterrupt, onResume);
        _owners.add(lease);
        return lease;
      } finally {
        if (use == AudioUse.call) _callPending = false;
      }
    });
  }

  Future<void> _release(AudioLease lease, {required bool resume}) =>
      _run(() async {
        final wasCurrent = identical(lease, _current);
        if (!_owners.remove(lease)) return;
        if (!resume) _restoreMedia = false;
        if (!wasCurrent) return;
        while (_owners.isNotEmpty) {
          final prior = _current!;
          if (!prior._closed && _restoreMedia) {
            try {
              await prior._resume!();
              return;
            } catch (error) {
              debugPrint('Audio restore failed: ${error.runtimeType}');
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
      });
}
