import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/music/catalog.dart';

/// Commands are bound to a single track. Events from an old WebView
/// cannot be attributed to a later presentation, even for the same video ID.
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

abstract interface class MusicPlayback {
  Stream<Map> get events;
  Future<void> send(String command, [Object? argument]);
  void dispose();
}

class AndroidMusicPlayback implements MusicPlayback {
  static const _channel = MethodChannel('app.kumaanime/music');
  static const _updates = EventChannel('app.kumaanime/music/events');

  static Future<String?> signingCertificateSha1() =>
      _channel.invokeMethod<String>('signingCertificateSha1');

  @override
  Stream<Map> get events => _updates.receiveBroadcastStream().cast<Map>();
  @override
  Future<void> send(String command, [Object? argument]) =>
      _channel.invokeMethod<void>(command, argument);
  @override
  void dispose() {
    // Android's MediaSessionService outlives the Flutter view.
  }
}

/// The system advances elapsed time using the reported rate. Position ticks
/// stay in Dart; only transport, queue and seek changes update Now Playing.
class IOSMusicRemote {
  IOSMusicRemote(Future<void> Function(String, Object?) command) {
    _active = this;
    _channel.setMethodCallHandler((call) => command(call.method, call.arguments));
  }

  static const _channel = MethodChannel('app.kumaanime/music/remote');
  static IOSMusicRemote? _active;
  bool _published = false;

  void update({
    required MusicTrack track,
    required int position,
    required int duration,
    required bool playing,
    required double speed,
    required bool canSkip,
  }) {
    if (_active != this || !track.isAudius) return;
    _published = true;
    unawaited(_channel.invokeMethod<void>('update', {
      'id': track.id,
      'title': track.title,
      'artist': track.artist,
      'art': track.art,
      'position': position,
      'duration': duration,
      'playing': playing,
      'speed': speed,
      'canSkip': canSkip,
    }));
  }

  void clear() {
    if (!_published || _active != this) return;
    _published = false;
    unawaited(_channel.invokeMethod<void>('clear'));
  }

  void dispose() {
    if (_active != this) return;
    clear();
    _active = null;
    _channel.setMethodCallHandler(null);
  }
}

class DesktopMusicPlayback implements MusicPlayback {
  final _updates = StreamController<Map>();
  final _queue = <Map>[];
  final _played = <int>[];
  final _remaining = <int>[];
  AudioPlayer? _player;
  int _index = -1, _repeat = 0, _request = 0;
  bool _sleepAtEnd = false;
  int _transportRevision = 0;
  Object? _error;
  double _volume = 1.0;
  double _rate = 1.0;
  bool _shuffle = false, _loading = false, _ended = false;
  Duration _position = Duration.zero, _duration = Duration.zero;
  Future<void> _commands = Future.value();

  @override
  Stream<Map> get events => _updates.stream;

  void _publish([Object? error]) {
    if (_updates.isClosed) return;
    _updates.add({
      'request': _request,
      'ended': _ended,
      'id': _index < 0 || _index >= _queue.length ? '' : _queue[_index]['id'],
      'index': _index,
      'position': _position.inMilliseconds,
      'duration': _duration.inMilliseconds,
      'playing': _player?.state == PlayerState.playing,
      'playWhenReady': _player?.state == PlayerState.playing,
      'loading': _loading,
      'shuffle': _shuffle,
      'lastInOrder': _shuffle && _remaining.isEmpty,
      'repeat': _repeat,
      'error': (_error ??= error)?.toString(),
    });
  }

  AudioPlayer _createPlayer() {
    final player = AudioPlayer();
    player.positionUpdater = TimerPositionUpdater(
      getPosition: player.getCurrentPosition,
      interval: const Duration(milliseconds: 500),
    );
    player.onPositionChanged.listen((p) {
      if (player != _player || _ended) return;
      if ((_position.inMilliseconds - p.inMilliseconds).abs() < 350) return;
      _position = p;
      _publish();
    });
    player.eventStream.listen(
      (event) {
        if (player != _player) return;
        if (event.eventType == AudioEventType.complete) {
          send('complete', player);
        } else if (event.eventType == AudioEventType.duration &&
            event.duration != null) {
          _duration = event.duration!;
          _publish();
        }
      },
      onError: (Object error) {
        if (player == _player) _publish(error);
      },
    );
    player.onPlayerStateChanged.listen((_) {
      if (player == _player) _publish();
    });
    return player;
  }

  void _resetOrder() {
    _remaining.clear();
    _played.clear();
    if (_shuffle) {
      for (var i = 0; i < _queue.length; i++) {
        if (i != _index) _remaining.add(i);
      }
      _remaining.shuffle();
    }
  }

  Future<void> _resume(AudioPlayer player, int revision) async {
    if (Platform.isIOS) {
      // Other in-app playback can change the shared AVAudioSession category.
      await AudioPlayer.global.setAudioContext(AudioContext());
    }
    if (revision != _transportRevision || _updates.isClosed) return;
    await player.resume();
    if (_rate != 1) await player.setPlaybackRate(_rate);
  }

  Future<void> _start(int index, {bool paused = false, int offset = 0}) async {
    if (index < 0 || index >= _queue.length) return;
    final revision = _transportRevision;
    final track = _queue[index];
    if (track['provider'] != 'audius')
      throw ArgumentError('Not an audio track');
    final last = _player;
    _player = null;
    await last?.dispose();
    if (_updates.isClosed) return;
    final player = _player = _createPlayer();
    _index = index;
    _error = null;
    _loading = true;
    _ended = false;
    _position = Duration(milliseconds: offset);
    _duration = Duration.zero;
    _publish();
    try {
      await player.setVolume(_volume);
      await player.setSource(UrlSource(track['url']));
      if (offset > 0) await player.seek(Duration(milliseconds: offset));
      if (!paused && revision == _transportRevision && !_updates.isClosed) {
        await _resume(player, revision);
      }
    } finally {
      _loading = false;
    }
    _publish();
  }

  @override
  Future<void> send(String command, [Object? argument]) {
    if (const {
      'pause',
      'stop',
      'setQueue',
      'next',
      'previous',
    }.contains(command)) {
      _transportRevision++;
    }
    final revision = _transportRevision;
    return _commands = _commands
        .then((_) => _execute(command, argument, revision))
        .catchError((Object e) {
          _loading = false;
          _publish(e);
        });
  }

  Future<void> _execute(String command, Object? arg, int revision) async {
    if (_updates.isClosed) return;
    if (command == 'setQueue') {
      final options = arg as Map;
      _request = options['request'] as int;
      _queue
        ..clear()
        ..addAll((options['tracks'] as List).cast<Map>());
      _index = options['index'];
      _repeat = options['repeat'];
      _shuffle = options['shuffle'];
      _sleepAtEnd = options['sleepAtEnd'] == true;
      _rate = options['speed'] as double? ?? 1;
      _resetOrder();
      return _start(
        _index,
        paused: options['paused'] == true || revision != _transportRevision,
        offset: options['position'] as int? ?? 0,
      );
    }
    if (command == 'setAudioOptions') {
      _rate = (arg as Map)['speed'] as double;
      await _player?.setPlaybackRate(_rate);
      return;
    }
    if (command == 'setVolume') {
      _volume = ((arg as num?)?.toDouble() ?? 1.0).clamp(0.0, 1.0);
      await _player?.setVolume(_volume);
      return;
    }
    if (_index < 0) return;
    final player = _player!;
    switch (command) {
      case 'play':
        if (revision != _transportRevision) return;
        if (_ended) return _start(_index);
        await _resume(player, revision);
      case 'pause':
        await player.pause();
      case 'stop':
        _index = -1;
        _queue.clear();
        _player = null;
        await player.dispose();
      case 'seek':
        _position = Duration(milliseconds: arg as int);
        if (_ended) {
          return _start(_index, paused: true, offset: _position.inMilliseconds);
        }
        await player.seek(_position);
      case 'shuffle':
        _shuffle = arg as bool;
        _resetOrder();
      case 'repeat':
        _repeat = arg as int;
      case 'append':
        if (_shuffle) {
          _remaining.insert(
            Random().nextInt(_remaining.length + 1),
            _queue.length,
          );
        }
        _queue.add(arg as Map);
      case 'insertAt':
        final map = arg as Map;
        final at = (map['index'] as int).clamp(0, _queue.length);
        _queue.insert(at, map['track'] as Map);
        if (at <= _index) _index++;
        if (_shuffle) {
          for (final order in [_played, _remaining]) {
            for (var i = 0; i < order.length; i++) {
              if (order[i] >= at) order[i]++;
            }
          }
          _remaining.add(at);
        }
      case 'prioritize':
        final at = arg as int;
        if (_shuffle && at >= 0 && at < _queue.length && at != _index) {
          _played.remove(at);
          _remaining
            ..remove(at)
            ..add(at);
        }
      case 'move':
        final map = arg as Map;
        final from = map['from'] as int;
        final to = map['to'] as int;
        if (from >= 0 &&
            from < _queue.length &&
            to >= 0 &&
            to < _queue.length &&
            from != to) {
          final item = _queue.removeAt(from);
          _queue.insert(to, item);
          if (_index == from) {
            _index = to;
          } else if (from < _index && to >= _index) {
            _index--;
          } else if (from > _index && to <= _index) {
            _index++;
          }
          if (_shuffle) {
            for (final order in [_played, _remaining]) {
              for (var i = 0; i < order.length; i++) {
                final value = order[i];
                if (value == from) {
                  order[i] = to;
                } else if (value > from && value <= to) {
                  order[i]--;
                } else if (value < from && value >= to) {
                  order[i]++;
                }
              }
            }
          }
        }
      case 'isolate':
        final current = _queue[_index];
        _queue
          ..clear()
          ..add(current);
        _index = _repeat = 0;
        _shuffle = false;
        _resetOrder();
      case 'sleepAtEnd':
        _sleepAtEnd = arg == true;
      case 'clearUpNext':
        if (arg is List<int>) {
          final removed = arg.toSet();
          final indices = <int, int>{};
          for (var i = 0; i < _queue.length; i++) {
            if (!removed.contains(i)) indices[i] = indices.length;
          }
          var i = 0;
          _queue.removeWhere((_) => removed.contains(i++));
          _index = indices[_index]!;
          for (final order in [_played, _remaining]) {
            order.removeWhere(removed.contains);
            for (var j = 0; j < order.length; j++) {
              order[j] = indices[order[j]]!;
            }
          }
        } else if (_index + 1 < _queue.length) {
          _queue.removeRange(_index + 1, _queue.length);
        }
      case 'remove':
        final index = arg as int;
        if (index < 0 || index >= _queue.length || index == _index) break;
        _queue.removeAt(index);
        if (index < _index) _index--;
        if (_shuffle) {
          for (final order in [_remaining, _played]) {
            order.remove(index);
            for (var i = 0; i < order.length; i++) {
              if (order[i] > index) order[i]--;
            }
          }
        }
      case 'previous':
        if (revision != _transportRevision) return;
        if (_shuffle && _played.isNotEmpty) {
          _remaining.add(_index);
          return _start(_played.removeLast());
        }
        return _start(_shuffle ? _index : (_index - 1) % _queue.length);
      case 'complete':
      case 'next':
        if (revision != _transportRevision) return;
        if (command == 'complete') {
          if (arg != player) return;
          if (_sleepAtEnd) {
            _ended = true;
            _position = _duration;
            break;
          }
          if (_repeat == 1) return _start(_index);
        }
        final last = _shuffle
            ? _remaining.isEmpty
            : _index == _queue.length - 1;
        if (last && command == 'complete' && _repeat != 2) {
          _ended = true;
          _position = _duration;
          break;
        }
        if (last) _resetOrder();
        if (_shuffle && _remaining.isNotEmpty) {
          _played.add(_index);
          return _start(_remaining.removeLast());
        }
        return _start((_index + 1) % _queue.length);
    }
    _publish();
  }

  @override
  void dispose() {
    _updates.close();
    _player?.dispose();
  }
}
