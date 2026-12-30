import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';

import 'package:kumaanime/core/social/profile_effect.dart';

/// Read frame deadlines without decoding a second copy of the animation.
Duration entranceDuration(
  Uint8List bytes,
  Duration limit, {
  required bool effect,
}) {
  final minimum = effect ? 1000 * ProfileEffectSettings.minSeconds : 400;
  final cap = limit.inMilliseconds.clamp(
    1,
    ProfileEffectSettings.maxSeconds * 1000,
  );
  final data = ByteData.sublistView(bytes);
  var ms = 0;
  if (bytes.length >= 12 && data.getUint32(8) == 0x57454250) {
    for (var offset = 12; offset + 8 <= bytes.length;) {
      final length = data.getUint32(offset + 4, Endian.little);
      if (offset + 8 + length > bytes.length) break;
      if (data.getUint32(offset) == 0x414e4d46 && length >= 16) {
        ms += data.getUint32(offset + 20, Endian.little) & 0xffffff;
        if (ms >= cap) break;
      }
      offset += 8 + length + (length & 1);
    }
  }
  return Duration(milliseconds: ms.clamp(minimum > cap ? cap : minimum, cap));
}

/// A waiting row keeps its cached still. An offscreen row withdraws its ticket.
class NameplateBudget {
  static const _limit = 3;
  static final _waiting = <void Function(), void Function()>{};
  static final _playing = <void Function(), void Function()>{};
  static final _clock = Stopwatch()..start();
  static int _overruns = 0, _cooldownUntil = 0;

  static bool request(void Function() start, void Function() cancel) {
    if (_clock.elapsedMilliseconds < _cooldownUntil) return false;
    if (_playing.isEmpty && _waiting.isEmpty) {
      _overruns = 0;
      SchedulerBinding.instance.addTimingsCallback(_timings);
    }
    if (_playing.length < _limit && _waiting.isEmpty) {
      _playing[start] = cancel;
      start();
    } else {
      _waiting[start] = cancel;
    }
    return true;
  }

  static void _timings(List<FrameTiming> frames) {
    for (final frame in frames) {
      if (frame.buildDuration.inMicroseconds > 20000 ||
          frame.rasterDuration.inMicroseconds > 20000) {
        _overruns++;
      } else {
        _overruns = 0;
      }
      if (_overruns < 3) continue;
      _cooldownUntil = _clock.elapsedMilliseconds + 4000;
      // Each cancellation also releases its ticket. Cancel the queue first.
      for (final stop in [..._waiting.values, ..._playing.values]) {
        stop();
      }
      return;
    }
  }

  static void release(void Function() start) {
    final wasPlaying = _playing.remove(start) != null;
    if (!wasPlaying && _waiting.remove(start) == null) return;
    if (_playing.isEmpty && _waiting.isEmpty) {
      SchedulerBinding.instance.removeTimingsCallback(_timings);
    } else if (wasPlaying && _waiting.isNotEmpty) {
      scheduleMicrotask(_startNext);
    }
  }

  static void _startNext() {
    while (_playing.length < _limit && _waiting.isNotEmpty) {
      final next = _waiting.keys.first;
      _playing[next] = _waiting.remove(next)!;
      next();
    }
  }
}
