import 'dart:async';

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

/// Commands are scoped to one selection. Only provider reports confirm playback.
abstract interface class MusicTransport {
  Future<void> play();
  Future<void> pause();
  Future<void> seek(int milliseconds);
  Future<void> close();
}

abstract interface class MusicGainPlayback {
  Future<void> setVolume(double volume);
}

abstract interface class MusicRatePlayback {
  Future<void> setRate(double rate);
}

/// The platform handles interruptions and may authorize a remote music session.
abstract interface class MusicPlayback {
  bool get supportsBackgroundPlayback;
  Stream<Map> get events;
  Future<MusicTransport?> connect(int request, String videoId);
  Future<void> send(String command, [Object? argument]);
  void dispose();
}

sealed class ChannelMusicTransport implements MusicTransport {
  ChannelMusicTransport(this._bridge, this.request);

  final MusicPlayback _bridge;
  final int request;
  bool seekable = false;

  @override
  Future<void> play() => _bridge.send('playMusic', {'request': request});

  @override
  Future<void> pause() => _bridge.send('pauseMusic', {'request': request});

  @override
  Future<void> close() => _bridge.send('closeMusic', {'request': request});

  @override
  Future<void> seek(int milliseconds) => _bridge.send('seekMusic', {
    'request': request,
    'milliseconds': milliseconds,
  });
}

final class NativeAudioTransport extends ChannelMusicTransport
    implements MusicRatePlayback, MusicGainPlayback {
  NativeAudioTransport(super.bridge, super.request);

  static const rates = [.25, .5, .75, 1.0, 1.25, 1.5, 1.75, 2.0];

  @override
  Future<void> setVolume(double volume) =>
      _bridge.send('volumeMusic', {'request': request, 'volume': volume});

  @override
  Future<void> setRate(double rate) =>
      _bridge.send('rateMusic', {'request': request, 'rate': rate});
}

/// A remote session never receives a seek before confirming the selected ID.
final class YouTubeMusicTransport extends ChannelMusicTransport {
  YouTubeMusicTransport(super.bridge, super.request);

  bool _started = false;
  int? _resumeAt;

  Future<void> connect(String videoId) =>
      _bridge.send('connectMusic', {'request': request, 'videoId': videoId});

  @override
  Future<void> seek(int milliseconds) async {
    if (!_started) {
      _resumeAt = milliseconds;
    } else if (seekable) {
      await super.seek(milliseconds);
    }
  }

  // Sending a seek before an identity match could move a different song.
  int? takeResumePosition() {
    _started = true;
    final target = _resumeAt;
    _resumeAt = null;
    return seekable ? target : null;
  }
}

class NativeMusicPlayback implements MusicPlayback {
  static const _channel = MethodChannel('app.kumaanime/music');
  static const _updates = EventChannel('app.kumaanime/music/events');
  int? _request;

  static final Stream<Map> _events = _updates
      .receiveBroadcastStream()
      .cast<Map>();

  @override
  bool get supportsBackgroundPlayback => false;

  @override
  Stream<Map> get events => _events;

  @override
  Future<MusicTransport?> connect(int request, String videoId) async => null;

  static Future<void> openLink(String videoId) async {
    final uri = Uri.https('music.youtube.com', '/watch', {'v': videoId});
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      throw PlatformException(code: 'music_unavailable');
    }
  }

  @override
  Future<void> send(String command, [Object? argument]) {
    final request = (argument as Map)['request'] as int;
    if (command == 'openMusic') {
      if (_request != request) throw PlatformException(code: 'music_focus');
      return _openMusic(argument);
    }
    if (command == 'acquireFocus') {
      _request = request;
    } else if (command == 'releaseFocus' && _request == request) {
      _request = null;
    }
    return _channel.invokeMethod<void>(command, argument);
  }

  Future<void> _openMusic(Map arguments) =>
      openLink(arguments['videoId'] as String);

  @override
  void dispose() {
    final request = _request;
    if (request != null) {
      unawaited(
        send('releaseFocus', {'request': request}).catchError((Object _) {}),
      );
    }
  }
}

class AndroidMusicPlayback extends NativeMusicPlayback {
  @override
  bool get supportsBackgroundPlayback => true;

  @override
  Future<void> _openMusic(Map arguments) =>
      NativeMusicPlayback._channel.invokeMethod<void>('openMusic', arguments);

  @override
  Future<MusicTransport> connect(int request, String videoId) async {
    final player = YouTubeMusicTransport(this, request);
    await player.connect(videoId);
    return player;
  }

  static Future<String?> signingCertificateSha1() => NativeMusicPlayback
      ._channel
      .invokeMethod<String>('signingCertificateSha1');
}
