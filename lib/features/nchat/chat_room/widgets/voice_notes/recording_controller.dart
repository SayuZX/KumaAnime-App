import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/messages/voiceNotePlayer.dart';
import 'package:kumaanime/core/messages/voiceNoteRecorder.dart';

/// Each take owns its microphone lease and its interruption callbacks.
typedef VoiceRecorderFactory = VoiceNoteRecorder Function({
  required ValueChanged<VoiceNoteTake?> onInterrupted,
  required VoidCallback onPause,
});

enum VoiceGesture { hold, cancel, lock }

enum VoiceProblem { denied, unsupported, failed, short, cancelled, busy }

VoiceGesture voiceGesture(Offset offset, TextDirection direction) {
  final across = direction == TextDirection.rtl ? offset.dx : -offset.dx;
  final up = -offset.dy;
  if (up >= 64 && up > across) return VoiceGesture.lock;
  return across >= 72 ? VoiceGesture.cancel : VoiceGesture.hold;
}

class NChatRecordingController extends ChangeNotifier {
  NChatRecordingController({
    required this.onSend,
    required this.onRecording,
    required this.onProblem,
    required this.haptics,
    this.createRecorder = VoiceNoteRecorder.new,
  });

  final ValueChanged<VoiceNoteTake> onSend;
  final ValueChanged<bool> onRecording;
  final ValueChanged<VoiceProblem> onProblem;
  final bool Function() haptics;
  final VoiceRecorderFactory createRecorder;
  VoiceNoteRecorder? _recorder;
  Future<void>? _releasing;
  VoiceNoteRecorder? get recorder => _recorder;
  VoiceNoteTake? _take;
  VoiceNoteTake? get take => _take;
  AppLifecycleListener? _lifecycle;
  Timer? _timer;
  bool _announced = false;
  bool _disposed = false;
  bool _starting = false;
  bool _finishing = false;
  bool _pausing = false;
  bool _holding = false;
  bool _cancelArmed = false;
  int _revision = 0;

  bool get active => _starting || _recorder != null || _take != null || _finishing;
  bool get holding => _holding;
  bool get cancelArmed => _cancelArmed;
  bool get busy => _starting || _finishing || _pausing;
  bool get paused => _recorder?.paused == true;

  void _announce(bool recording) {
    if (_announced == recording) return;
    _announced = recording;
    onRecording(recording);
  }

  Future<void> start({required bool hold}) async {
    if (_disposed || active) return;
    final revision = ++_revision;
    _holding = hold;
    _starting = true;
    _cancelArmed = false;
    final release = _releasing;
    if (release != null) {
      await release;
      if (_disposed || revision != _revision) return;
    }
    final recorder = _recorder = createRecorder(
      onInterrupted: (take) {
        if (_cancelArmed && revision == _revision) {
          if (take != null) unawaited(take.discard());
          _reset();
          notifyListeners();
        } else {
          _preview(revision, take);
        }
      },
      onPause: () {
        if (revision != _revision || _finishing) return;
        if (_cancelArmed) {
          unawaited(discard());
          return;
        }
        _holding = false;
        _announce(false);
        notifyListeners();
      },
    );
    _lifecycle = AppLifecycleListener(
      onHide: suspend,
      onPause: suspend,
    );
    notifyListeners();
    final result = await recorder.start();
    if (revision != _revision || !identical(recorder, _recorder)) return;
    _starting = false;
    if (result == VoiceRecordStart.cancelled && recorder.active) return;
    if (result != VoiceRecordStart.started) {
      _reset();
      notifyListeners();
      if (result != VoiceRecordStart.cancelled) {
        onProblem(switch (result) {
          VoiceRecordStart.denied => VoiceProblem.denied,
          VoiceRecordStart.unavailable => VoiceProblem.unsupported,
          VoiceRecordStart.busy => VoiceProblem.busy,
          _ => VoiceProblem.failed,
        });
      }
      return;
    }
    if (haptics()) unawaited(HapticFeedback.lightImpact());
    _announce(true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (paused || _finishing) return;
      // Leave room for the AAC container below the 10 MiB audio upload cap.
      if (recorder.elapsedMs >= const Duration(minutes: 20).inMilliseconds) {
        unawaited(finish());
        return;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  void drag(Offset offset, TextDirection direction) {
    if (!_holding || _finishing) return;
    final action = voiceGesture(offset, direction);
    final cancel = action == VoiceGesture.cancel;
    if (action == VoiceGesture.lock) {
      _holding = false;
    } else if (_cancelArmed == cancel) {
      return;
    }
    _cancelArmed = cancel;
    if (haptics()) unawaited(HapticFeedback.selectionClick());
    notifyListeners();
  }

  void release({bool cancelled = false}) {
    if (!_holding) return;
    _holding = false;
    if (_starting || _cancelArmed || cancelled) {
      if (_cancelArmed && !cancelled) onProblem(VoiceProblem.cancelled);
      unawaited(discard());
    } else {
      unawaited(finish());
    }
  }

  Future<void> togglePause() async {
    final recorder = _recorder;
    if (busy || recorder == null) return;
    _pausing = true;
    notifyListeners();
    final changed = await recorder.setPaused(!recorder.paused);
    if (!identical(_recorder, recorder) || _finishing) return;
    _pausing = false;
    if (!changed) onProblem(VoiceProblem.failed);
    _announce(!recorder.paused);
    notifyListeners();
  }

  void suspend() {
    if (_finishing || _recorder == null) return;
    if (_starting || _cancelArmed) {
      unawaited(discard());
    } else {
      unawaited(finish());
    }
  }

  Future<void> finish() async {
    final recorder = _recorder;
    if (_starting || _finishing || recorder == null) return;
    final revision = _revision;
    _holding = false;
    _finishing = true;
    _announce(false);
    notifyListeners();
    final take = await recorder.stop();
    _preview(revision, take);
  }

  void _preview(int revision, VoiceNoteTake? take) {
    if (identical(take, _take) && _recorder == null) return;
    if (revision != _revision || _disposed) {
      if (take != null) unawaited(take.discard());
      return;
    }
    final short = (_recorder?.elapsedMs ?? 0) < VoiceNoteRecorder.minimumMs;
    _reset();
    _take = take;
    notifyListeners();
    if (take == null)
      onProblem(short ? VoiceProblem.short : VoiceProblem.failed);
  }

  Future<void> send() async {
    final take = _take;
    if (take == null || busy) return;
    final revision = _revision;
    _finishing = true;
    notifyListeners();
    await _stopPreview();
    if (revision != _revision) return;
    _reset();
    notifyListeners();
    if (haptics()) unawaited(HapticFeedback.selectionClick());
    onSend(take);
  }

  Future<void> _stopPreview() async {
    final player = VoiceNotePlayer.instance;
    if (player.owns(this)) await player.stop();
  }

  Future<void> discard({bool recordAgain = false}) async {
    if (!active) return;
    final recorder = _recorder;
    final take = _take;
    final pending = _starting;
    _reset();
    final revision = _revision;
    if (!_disposed) notifyListeners();
    if (pending) {
      recorder?.cancelPending();
    } else if (recorder != null) {
      // Keep the input usable, but don't race a native stop for the same mic.
      final release = _releasing = recorder.cancel();
      try {
        await release;
      } finally {
        _releasing = null;
      }
    }
    if (take != null) {
      await _stopPreview();
      await take.discard();
    }
    if (recordAgain && revision == _revision && !_disposed)
      await start(hold: false);
  }

  void _reset() {
    _revision++;
    _lifecycle?.dispose();
    _lifecycle = null;
    _timer?.cancel();
    _timer = null;
    _holding = _starting = _finishing = _pausing = _cancelArmed = false;
    _recorder = null;
    _take = null;
    _announce(false);
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(discard());
    super.dispose();
  }
}
