import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/audio_session_manager.dart';
import 'package:kumaanime/core/audio/microphone_levels.dart';
import 'package:kumaanime/features/nchat/permissions/permission_sheet.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

class VoiceNoteTake {
  final String path;
  final int durationMs;
  final List<int> waveform;

  const VoiceNoteTake({
    required this.path,
    required this.durationMs,
    required this.waveform,
  });

  Future<void> discard() => _deleteRecording(path);
}

Future<void> _deleteRecording(String path) async {
  try {
    await File(path).delete();
  } on PathNotFoundException {
    // The native recorder already removed a cancelled take.
  } on FileSystemException catch (error) {
    Logs.messages.log(
      'Could not remove recording: ${error.osError?.errorCode}',
    );
  }
}

enum VoiceRecordStart { started, denied, unavailable, busy, cancelled, failed }

/// One recorder per take. Native stop, user cancellation and call takeover
/// share a single finalization, including when permission is still pending.
class VoiceNoteRecorder {
  VoiceNoteRecorder({required this.onInterrupted, required this.onPause});

  static const waveformBars = 40;
  static const minimumMs = 800;
  static const _sampleEvery = Duration(milliseconds: 90);
  final ValueChanged<VoiceNoteTake?> onInterrupted;
  final VoidCallback onPause;
  final AudioRecorder _recorder = AudioRecorder();
  final _clock = Stopwatch();
  final _samples = <int>[];
  final levels = ValueNotifier<int>(0);
  StreamSubscription<Amplitude>? _amplitudes;
  StreamSubscription<RecordState>? _states;
  AudioLease? _lease;
  String? _path;
  Future<void>? _starting;
  Future<VoiceNoteTake?>? _finishing;
  bool _cancelled = false;
  bool _interrupted = false;
  bool _recording = false;
  bool _manualPause = false;

  bool get active => _recording;
  bool get paused => _recording && !_clock.isRunning;
  int get elapsedMs => _clock.elapsedMilliseconds;
  List<int> get samples => _samples;

  Future<VoiceRecordStart> start() async {
    final focus = AudioSessionManager.instance;
    final revision = focus.callRevision;
    try {
      if (focus.inCall) return VoiceRecordStart.busy;
      if (Platform.isAndroid || Platform.isIOS) {
        final allowed = await NChatPermissionSheet.microphone(
          () => focus.callRevision == revision,
          voiceNote: true,
        );
        if (!allowed) return VoiceRecordStart.denied;
      } else if (!await _recorder.hasPermission()) {
        return VoiceRecordStart.denied;
      }
      if (_cancelled) return VoiceRecordStart.cancelled;
      if (!await _recorder.isEncoderSupported(AudioEncoder.aacLc)) {
        return VoiceRecordStart.unavailable;
      }
      final directory = await getTemporaryDirectory();
      if (_cancelled) return VoiceRecordStart.cancelled;
      if (focus.callRevision != revision) return VoiceRecordStart.busy;
      final lease = _lease = await focus.acquire(
        AudioUse.recording,
        onInterrupt: _interrupt,
      );
      if (lease == null) return VoiceRecordStart.busy;
      if (_cancelled || !lease.isActive || _interrupted)
        return VoiceRecordStart.cancelled;
      final settings = NChatSettings.instance;
      final path = _path =
          '${directory.path}/vn_${DateTime.now().microsecondsSinceEpoch}.m4a';
      _states = _recorder.onStateChanged().listen((state) {
        if (!_recording || _finishing != null) return;
        if (state == RecordState.pause) {
          if (_manualPause) {
            _manualPause = false;
            return;
          }
          _clock.stop();
          _amplitudes?.pause();
          onPause();
        } else if (state == RecordState.stop) {
          unawaited(_completeUnexpectedStop());
        }
      }, onError: (Object error) => unawaited(_completeUnexpectedStop()));
      _starting = _recorder.start(
        RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: settings.flag('dataSaver') || settings.flag('lowBandwidth')
              ? 32000
              : 64000,
          sampleRate: 44100,
          numChannels: 1,
          echoCancel: settings.flag('echoCancellation'),
          autoGain: settings.flag('autoGain'),
          noiseSuppress: settings.flag('noiseSuppression'),
        ),
        path: path,
      );
      await _starting;
      _recording = true;
      _clock.start();
      if (_cancelled || _interrupted) return VoiceRecordStart.cancelled;
      _amplitudes =
          microphoneLevels(
            _recorder.getAmplitude,
            interval: _sampleEvery,
          ).listen(
            (amplitude) {
              if (!_clock.isRunning || !amplitude.current.isFinite) return;
              final level = ((amplitude.current + 48) / 48).clamp(0.0, 1.0);
              _samples.add((level * 100).round());
              levels.value++;
            },
            onError: (Object error) =>
                Logs.messages.log('Microphone metering: ${error.runtimeType}'),
          );
      return VoiceRecordStart.started;
    } on Exception catch (error) {
      Logs.messages.log('Voice recording failed: ${error.runtimeType}');
      return VoiceRecordStart.failed;
    } finally {
      if ((!_recording && !_interrupted) || _cancelled)
        await _finish(discard: true);
    }
  }

  void cancelPending() => _cancelled = true;

  Future<bool> setPaused(bool value) async {
    if (!_recording || _finishing != null || _lease?.isActive != true)
      return false;
    try {
      if (value) {
        if (paused) return true;
        _manualPause = true;
        _amplitudes?.pause();
        await _recorder.pause();
        _clock.stop();
      } else {
        if (!paused) return true;
        await _recorder.resume();
        if (_finishing == null) {
          _clock.start();
          _amplitudes?.resume();
        }
      }
      return _finishing == null;
    } on Exception catch (error) {
      if (value && _finishing == null) _amplitudes?.resume();
      _manualPause = false;
      Logs.messages.log('Voice pause failed: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> _interrupt() async {
    _interrupted = true;
    final finalizing = _finishing != null;
    final take = await _finish(discard: _cancelled);
    if (finalizing) return;
    if (_cancelled) {
      await take?.discard();
    } else {
      onInterrupted(take);
    }
  }

  Future<void> _completeUnexpectedStop() async {
    if (_finishing != null) return;
    final take = await _finish(discard: true);
    if (!_cancelled) onInterrupted(take);
  }

  Future<VoiceNoteTake?> stop() => _finish(discard: false);

  Future<void> cancel() async {
    _cancelled = true;
    await _finish(discard: true);
  }

  Future<VoiceNoteTake?> _finish({required bool discard}) =>
      _finishing ??= _close(discard);

  Future<VoiceNoteTake?> _close(bool discard) async {
    final path = _path;
    String? result;
    try {
      try {
        await _starting;
      } finally {
        _clock.stop();
        await _amplitudes?.cancel();
        await _states?.cancel();
      }
      if (_recording) {
        _recording = false;
        if (discard || elapsedMs < minimumMs) {
          await _recorder.cancel();
        } else {
          result = await _recorder.stop();
          if (result != null && await File(result).length() <= 0) result = null;
        }
      }
    } on Exception catch (error) {
      result = null;
      Logs.messages.log('Voice finalization failed: ${error.runtimeType}');
    } finally {
      _clock.stop();
      _recording = false;
      levels.dispose();
      try {
        await _recorder.dispose();
      } on Exception catch (error) {
        Logs.messages.log('Voice disposal failed: ${error.runtimeType}');
      }
      if (path != null && path != result) await _deleteRecording(path);
      final lease = _lease;
      _lease = null;
      if (!_interrupted && lease != null) {
        // A call may be awaiting this same native stop before it can own focus.
        unawaited(lease.release());
      }
    }
    if (result == null) return null;
    return VoiceNoteTake(
      path: result,
      durationMs: elapsedMs,
      waveform: downsample(_samples),
    );
  }

  static List<int> downsample(List<int> samples) {
    if (samples.length <= waveformBars) return List.unmodifiable(samples);
    return List.generate(waveformBars, (i) {
      final start = i * samples.length ~/ waveformBars;
      final end = (i + 1) * samples.length ~/ waveformBars;
      var peak = 0;
      for (var j = start; j < end; j++) {
        peak = math.max(peak, samples[j]);
      }
      return peak;
    }, growable: false);
  }
}
