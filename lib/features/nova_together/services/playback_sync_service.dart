import 'dart:math' as math;

import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart'
    show WatchSeed;

typedef WatchEntry = ({
  WatchSeed seed,
  String key,
  int votes,
  bool voted,
  int at,
});

WatchEntry _entry(Map<String, dynamic> row) => (
  seed: (
    contentId: row['contentId'] as String,
    unitId: row['unitId'] as String,
  ),
  key: row['key'] as String? ?? '',
  votes: row['votes'] as int? ?? 0,
  voted: row['voted'] == true,
  at: row['at'] as int? ?? 0,
);

List<WatchEntry> watchEntries(Object? rows) => (rows as List)
    .cast<Map<String, dynamic>>()
    .map(_entry)
    .toList(growable: false);

final class TogetherState {
  TogetherState.fromMap(Map<String, dynamic> data)
    : revision = data['revision'] as int,
      serverTime = data['serverTime'] as int,
      position = data['position'] as int,
      startsAt = data['startsAt'] as int,
      speed = (data['speed'] as num).toDouble(),
      playing = data['playing'] == true,
      current = data['current'] == null ? null : _entry(data['current']),
      queue = watchEntries(data['queue']),
      ready = (data['ready'] as List).cast<String>().toSet(),
      buffering = (data['buffering'] as List).cast<String>().toSet();

  final int revision, serverTime, position, startsAt;
  final double speed;
  final bool playing;
  final WatchEntry? current;
  final List<WatchEntry> queue;
  final Set<String> ready, buffering;
}

/// Server position already includes playback up to serverTime. Extrapolate
/// only the trip back plus monotonic time since receipt, never device UTC.
final class PlaybackSyncService {
  TogetherState? _state;
  TogetherState? get state => _state;
  int _receipt = 0;
  int _transit = 0;
  int _minTransit = 600;

  bool accept(
    TogetherState next, {
    required Duration roundTrip,
    required Duration elapsed,
  }) {
    final old = _state;
    if (old != null &&
        (next.revision < old.revision ||
            next.revision == old.revision &&
                next.serverTime < old.serverTime)) {
      return false;
    }
    _state = next;
    _receipt = elapsed.inMilliseconds;
    // Resolver and database work on a command can dwarf network latency.
    final half = roundTrip.inMilliseconds ~/ 2;
    _minTransit = math.min(_minTransit, half);
    _transit = math.min(half, _minTransit + 80);
    return true;
  }

  int _serverNow(Duration elapsed) =>
      _state!.serverTime + _transit + elapsed.inMilliseconds - _receipt;

  int remaining(Duration elapsed) {
    if (_state?.playing != true || _state!.startsAt == 0) return 0;
    return math.max(0, _state!.startsAt - _serverNow(elapsed));
  }

  Duration position(Duration elapsed) {
    final s = _state!;
    final sinceStart = _serverNow(elapsed) - math.max(s.serverTime, s.startsAt);
    final delta = s.playing ? (math.max(0, sinceStart) * s.speed).round() : 0;
    return Duration(milliseconds: s.position + delta);
  }

  /// Slow, bounded corrections avoid repeatedly flushing the decoder. A seek
  /// or late join is a discontinuity and must catch up immediately.
  ({Duration? seek, double speed, bool play}) correction({
    required Duration elapsed,
    required Duration local,
    required Duration duration,
    required bool buffering,
    bool force = false,
  }) {
    final s = _state!;
    final target = position(elapsed);
    final play = s.playing && remaining(elapsed) == 0 && target < duration;
    final clamped = target > duration ? duration : target;
    final drift = (clamped - local).inMilliseconds;
    final difference = drift.abs();
    final jump =
        difference >
            (force
                ? 80
                : play
                ? 1100
                : 180) &&
        (!buffering || !play || force);
    final nudge = !jump && difference >= 220 && play && !buffering
        ? (drift / 8000).clamp(-.045, .045)
        : 0.0;
    return (
      seek: jump ? clamped : null,
      speed: (s.speed + nudge).clamp(.5, 2.0),
      play: play,
    );
  }
}
