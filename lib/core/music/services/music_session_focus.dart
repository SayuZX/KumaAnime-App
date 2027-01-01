import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// audio_session has a single process-wide request, including when a focus
/// request is denied. A late release must never abandon a newer selection.
final class MusicSessionFocus {
  MusicSessionFocus(AudioSession session) : _activate = session.setActive;

  @visibleForTesting
  MusicSessionFocus.withActivation(this._activate);

  final Future<bool> Function(bool) _activate;
  Future<void> _serial = Future.value();
  int? _requested;
  bool _active = false;

  Future<bool> acquire(int request) {
    _requested = request;
    final pending = _serial.then((_) async {
      if (_requested != request) return false;
      if (!_active) {
        _active = await _activate(true);
        if (!_active) await _activate(false);
      }
      return _active && _requested == request;
    });
    _serial = pending.then<void>((_) {}, onError: (Object _) {});
    return pending;
  }

  Future<void> release(int request) {
    if (_requested != request) return _serial;
    _requested = null;
    return _serial = _serial.then((_) async {
      if (!_active || _requested != null) return;
      _active = false;
      try {
        await _activate(false);
      } on PlatformException catch (error) {
        debugPrint('Music focus release failed: ${error.code}');
      }
    });
  }
}
