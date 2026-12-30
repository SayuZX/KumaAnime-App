import 'dart:async';

import 'package:flutter/services.dart';

/// Only a currently presented, official IFrame can receive transport commands.
abstract interface class YouTubePlayback {
  Future<void> play();
  Future<void> pause();
  Future<void> seek(int milliseconds);
  Future<void> setVolume(double volume);
  Future<void> close();
}

abstract interface class MusicRatePlayback {
  Future<void> setRate(double rate);
}

/// Platform integration is limited to audio focus, route and network events.
/// There is deliberately no second player, queue or background media session.
abstract interface class MusicPlayback {
  Stream<Map> get events;
  Future<void> send(String command, [Object? argument]);
  void dispose();
}

class NativeMusicPlayback implements MusicPlayback {
  static const _channel = MethodChannel('app.kumaanime/music');
  static const _updates = EventChannel('app.kumaanime/music/events');
  int? _request;

  static final Stream<Map> _events = _updates
      .receiveBroadcastStream()
      .cast<Map>();

  @override
  Stream<Map> get events => _events;

  @override
  Future<void> send(String command, [Object? argument]) {
    final request = (argument as Map)['request'] as int;
    if (command == 'acquireFocus') {
      _request = request;
    } else if (command == 'releaseFocus' && _request == request) {
      _request = null;
    }
    return _channel.invokeMethod<void>(command, argument);
  }

  @override
  void dispose() {
    final request = _request;
    if (request != null) {
      unawaited(send('releaseFocus', {'request': request}));
    }
  }
}

class AndroidMusicPlayback extends NativeMusicPlayback {
  static Future<String?> signingCertificateSha1() => NativeMusicPlayback
      ._channel
      .invokeMethod<String>('signingCertificateSha1');
}
