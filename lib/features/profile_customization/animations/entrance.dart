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

/// Profile, avatar and nameplate entrances share one decoder budget. A waiting
/// row keeps its still and withdraws its ticket as soon as it leaves the view.
abstract final class CosmeticBudget {
  static final _waiting = <void Function(), ({void Function() cancel, int limit, bool priority})>{};
  static final _playing = <void Function(), void Function()>{};
  static final _clock = Stopwatch()..start();
  static int _overruns = 0, _cooldownUntil = 0;
  static bool _scheduled = false;
  static Timer? _resumeTimer;

  static bool request(
    void Function() start,
    void Function() cancel, {
    required int limit,
    bool priority = false,
  }) {
    final remaining = _cooldownUntil - _clock.elapsedMilliseconds;
    if (remaining > 0 || _resumeTimer != null) {
      // Lists keep their stills. A newly opened profile has no still, so keep
      // its cancellable ticket until the cooldown expires, not a running ticker.
      if (!priority) return false;
      _waiting[start] = (cancel: cancel, limit: limit + 1, priority: true);
      _resumeTimer ??= Timer(Duration(milliseconds: remaining), () {
        _resumeTimer = null;
        _cooldownUntil = 0;
        _startNext();
      });
      return true;
    }
    if (!priority && _waiting.length >= limit * 2) return false;
    // A profile shares one decoder ticket for all layers. Unlike WebP
    // entrances, looping avatars need not finish during the profile visit.
    if ((_playing.length < limit && _waiting.isEmpty) ||
        (priority && _playing.length <= limit)) {
      _start(start, cancel);
    } else {
      _waiting[start] = (
        cancel: cancel,
        limit: priority ? limit + 1 : limit,
        priority: priority,
      );
    }
    return true;
  }

  static void _start(void Function() start, void Function() cancel) {
    if (_playing.isEmpty) {
      _overruns = 0;
      SchedulerBinding.instance.addTimingsCallback(_timings);
    }
    _playing[start] = cancel;
    start();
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
      for (final stop in [
        for (final ticket in _waiting.values) ticket.cancel,
        ..._playing.values,
      ]) {
        stop();
      }
      return;
    }
  }

  static void release(void Function() start) {
    final wasPlaying = _playing.remove(start) != null;
    if (!wasPlaying && _waiting.remove(start) == null) return;
    if (wasPlaying && _playing.isEmpty) {
      SchedulerBinding.instance.removeTimingsCallback(_timings);
    }
    if (_waiting.isEmpty) {
      _resumeTimer?.cancel();
      _resumeTimer = null;
    } else if (_resumeTimer == null && !_scheduled) {
      _scheduled = true;
      scheduleMicrotask(_startNext);
    }
  }

  static void _startNext() {
    _scheduled = false;
    while (_resumeTimer == null && _waiting.isNotEmpty) {
      // A queued profile has the same extra slot as a direct request. A list
      // entry blocked behind a looping avatar must not starve the profile.
      void Function()? start;
      for (final entry in _waiting.entries) {
        if (_playing.length >= entry.value.limit) continue;
        start ??= entry.key;
        if (entry.value.priority) {
          start = entry.key;
          break;
        }
      }
      if (start == null) break;
      _start(start, _waiting.remove(start)!.cancel);
    }
  }
}
