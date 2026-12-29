import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/voice_note_output.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

enum VoiceIssue { busy, playback, output }

/// Identity is a message in a mounted queue, not a URL. Forwarded notes can
/// legitimately have the same bytes and different successors.
final class VoiceSource {
  const VoiceSource({
    required this.owner,
    required this.id,
    required this.duration,
    required this.resolve,
    required this.valid,
    required this.onIssue,
    this.mediaUrl,
    this.cancelDownload,
    this.next,
  });

  final Object owner;
  final String id;
  final String? mediaUrl;
  final Duration duration;
  final Future<String?> Function(bool automatic) resolve;
  final VoidCallback? cancelDownload;
  final bool Function() valid;
  final ValueChanged<VoiceIssue> onIssue;
  final VoiceSource? Function()? next;
}

final class VoiceNotePlayer extends ChangeNotifier {
  VoiceNotePlayer._();

  static final instance = VoiceNotePlayer._();
  final _focus = AudioSessionManager.instance;
  late final _output = VoiceNoteOutput(_focusLost);
  AudioLease? _lease;
  AudioPlayer? _player;
  AppLifecycleListener? _lifecycle;
  Future<void> _native = Future.value();
  StreamSubscription<AudioEvent>? _events;
  StreamSubscription<Duration>? _positions;
  VoiceSource? _source;
  VoiceSource? get source => _source;
  int _revision = 0;
  bool _downloading = false;
  bool _resume = false;
  bool playing = false;
  bool loading = false;
  double speed = 1;
  VoiceOutput output = VoiceOutput.automatic;
  Duration duration = Duration.zero;
  final position = ValueNotifier(Duration.zero);

  bool owns(Object owner, [String? id]) =>
      identical(_source?.owner, owner) && (id == null || id == _source?.id);

  /// No lease operation runs inside the native queue. A call can interrupt a
  /// download immediately and still await any native operation already sent.
  Future<void> _serialize(Future<void> Function() action) {
    final next = _native.then((_) => action());
    _native = next.catchError((Object error) {
      Logs.messages.log('Voice transport: ${error.runtimeType}');
    });
    return next;
  }

  int _invalidate() {
    final revision = ++_revision;
    _resume = false;
    if (_downloading) {
      _downloading = false;
      _source?.cancelDownload?.call();
    }
    return revision;
  }

  Future<void> toggle(VoiceSource note) async {
    if (owns(note.owner, note.id) && (playing || loading || _resume)) {
      await _pause();
      return;
    }
    await _play(
      note,
      from: owns(note.owner, note.id) ? position.value : Duration.zero,
    );
  }

  Future<void> _play(
    VoiceSource note, {
    required Duration from,
    bool automatic = false,
  }) async {
    if (!note.valid()) return;
    if (_focus.inCall || _focus.activeUse == AudioUse.recording) {
      if (!automatic && _resume) await _pause();
      if (!automatic && note.valid()) note.onIssue(VoiceIssue.busy);
      return;
    }
    final revision = _invalidate();
    final call = _focus.callRevision;
    final same = owns(note.owner, note.id);
    _source = note;
    if (!same && !automatic) {
      output = switch (NChatSettings.instance.text('audioOutput')) {
        'earpiece' => VoiceOutput.earpiece,
        'speaker' => VoiceOutput.speaker,
        'bluetooth' => VoiceOutput.bluetooth,
        _ => VoiceOutput.automatic,
      };
    }
    if (!same || duration <= Duration.zero) duration = note.duration;
    position.value = from;
    playing = false;
    loading = true;
    _lifecycle ??= AppLifecycleListener(
      onHide: _background,
      onPause: _background,
    );
    notifyListeners();
    bool current() =>
        revision == _revision && note.valid() && call == _focus.callRevision;
    try {
      await _serialize(_close);
      if (!current()) return;
      _downloading = true;
      final path = await note.resolve(automatic);
      if (revision == _revision) _downloading = false;
      if (!current()) return;
      if (path == null || path.isEmpty) {
        if (!automatic) note.onIssue(VoiceIssue.playback);
        return;
      }
      if (!automatic && !same && output == VoiceOutput.bluetooth) {
        if (!await VoiceNoteOutput.allowBluetooth())
          throw VoiceOutputUnavailable();
        if (!current()) return;
      }
      if (_lease == null) {
        final lease = await _focus.acquire(
          AudioUse.voiceNote,
          onInterrupt: _interrupt,
          onResume: _restore,
        );
        if (!current()) {
          await lease?.release();
          return;
        }
        if (lease == null) {
          if (!automatic) note.onIssue(VoiceIssue.busy);
          return;
        }
        _lease = lease;
      }
      if (_lease?.isActive != true) return;
      await _serialize(() async {
        if (!current()) return;
        final player = _player = AudioPlayer();
        player.positionUpdater = TimerPositionUpdater(
          getPosition: player.getCurrentPosition,
          interval: const Duration(milliseconds: 100),
        );
        _events = player.eventStream.listen(
          (event) {
            if (revision != _revision) return;
            if (event.eventType == AudioEventType.complete) {
              unawaited(_completed(note));
            } else if (event.eventType == AudioEventType.duration) {
              _setDuration(event.duration);
            }
          },
          onError: (Object error) {
            if (revision == _revision && playing) {
              note.onIssue(VoiceIssue.playback);
              unawaited(stop());
            }
          },
        );
        _positions = player.onPositionChanged.listen((value) {
          if (revision == _revision && playing) position.value = value;
        });
        await _output.activate(player, output);
        if (!current()) return;
        await player
            .setSource(DeviceFileSource(path))
            .timeout(const Duration(seconds: 5));
        if (!current()) return;
        _setDuration(await player.getDuration());
        if (!current()) return;
        if (from > Duration.zero && duration > Duration.zero) {
          await player
              .seek(
                from < duration
                    ? from
                    : duration - const Duration(milliseconds: 1),
              )
              .timeout(const Duration(seconds: 3));
        }
        if (!current()) return;
        await player.resume();
        if (!current()) return;
        if (speed != 1) await player.setPlaybackRate(speed);
        if (!current()) return;
        playing = true;
        loading = false;
        notifyListeners();
      });
    } on VoiceOutputUnavailable {
      if (revision == _revision) {
        output = VoiceOutput.automatic;
        note.onIssue(VoiceIssue.output);
      }
    } on Exception catch (error) {
      Logs.messages.log('Voice playback: ${error.runtimeType}');
      if (revision == _revision) note.onIssue(VoiceIssue.playback);
    } finally {
      if (revision == _revision && !playing) {
        if (note.valid()) {
          await _pause();
        } else {
          await stop();
        }
      }
    }
  }

  void _setDuration(Duration? value) {
    if (value == null || value <= Duration.zero || duration == value) return;
    duration = value;
    notifyListeners();
  }

  Future<void> _completed(VoiceSource note) async {
    final next = playing && note.valid() ? note.next?.call() : null;
    if (next == null || !next.valid() || _focus.inCall) {
      await stop();
    } else {
      await _play(next, from: Duration.zero, automatic: true);
    }
  }

  Future<void> seek(VoiceSource note, double fraction) async {
    final selected = owns(note.owner, note.id);
    final length = selected ? duration : note.duration;
    if (length.inMilliseconds <= 0 || !fraction.isFinite) return;
    final target = Duration(
      milliseconds: (length.inMilliseconds * fraction).round().clamp(
        0,
        length.inMilliseconds - 1,
      ),
    );
    if (!selected) return _play(note, from: target);
    if (loading) return;
    position.value = target;
    if (!playing) {
      if (_resume) await _pause();
      return;
    }
    final revision = _revision;
    try {
      await _serialize(() async {
        if (revision == _revision) {
          await _player?.seek(target).timeout(const Duration(seconds: 3));
        }
      });
    } on Exception {
      if (revision == _revision) note.onIssue(VoiceIssue.playback);
    }
  }

  Future<void> cycleSpeed() async {
    final next = speed == 1
        ? 1.5
        : speed == 1.5
        ? 2.0
        : 1.0;
    try {
      await _serialize(() async {
        if (playing) await _player?.setPlaybackRate(next);
        speed = next;
        notifyListeners();
      });
    } on Exception {
      _source?.onIssue(VoiceIssue.playback);
    }
  }

  Future<void> selectOutput(VoiceOutput value) async {
    if (output == value) return;
    output = value;
    final note = _source;
    if (note != null && playing) {
      await _play(note, from: position.value);
    } else {
      notifyListeners();
    }
  }

  Future<void> _interrupt() async {
    final canResume = playing && _focus.inCall;
    _invalidate();
    _resume = canResume;
    playing = loading = false;
    notifyListeners();
    await _serialize(_close);
    if (!_resume) {
      final lease = _lease;
      _lease = null;
      if (lease != null) unawaited(lease.release());
    }
  }

  Future<void> _restore() async {
    final note = _source;
    if (!_resume || note == null || !note.valid()) {
      unawaited(stop());
      return;
    }
    unawaited(_play(note, from: position.value));
  }

  void _focusLost() {
    output = VoiceOutput.automatic;
    unawaited(_pause(restoreMedia: false));
  }

  void _background() {
    if (playing || loading || _resume) unawaited(_pause());
  }

  Future<void> _pause({bool restoreMedia = true, bool clear = false}) async {
    _invalidate();
    playing = loading = false;
    if (clear) {
      _source = null;
      duration = Duration.zero;
      position.value = Duration.zero;
    }
    _lifecycle?.dispose();
    _lifecycle = null;
    final lease = _lease;
    _lease = null;
    notifyListeners();
    try {
      await _serialize(_close);
    } finally {
      await lease?.release(resume: restoreMedia);
    }
  }

  Future<void> stop() => _pause(clear: true);

  Future<void> _close() async {
    final player = _player;
    _player = null;
    await _events?.cancel();
    _events = null;
    await _positions?.cancel();
    _positions = null;
    try {
      await player?.dispose();
    } on Exception catch (error) {
      Logs.messages.log('Voice disposal: ${error.runtimeType}');
    } finally {
      await _output.release();
    }
  }
}
