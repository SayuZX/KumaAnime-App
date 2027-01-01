import 'dart:async';

/// One retry chain per selection. A stable link can resolve to a different CDN
/// object on the next open. Never retry missing grants or unsupported formats.
final class PlaybackRecovery {
  int _attempts = 0;
  int _lastRetryPosition = 0;
  Timer? _timer;

  void reset() {
    _timer?.cancel();
    _timer = null;
    _attempts = 0;
    _lastRetryPosition = 0;
  }

  void progressed(int milliseconds) {
    if (_attempts > 0 && milliseconds - _lastRetryPosition >= 20000) reset();
  }

  bool schedule(String reason, int position, void Function() retry) {
    final limit = switch (reason) {
      'network' => 3,
      'expired' => 1,
      _ => 0,
    };
    if (_attempts >= limit) return false;
    _lastRetryPosition = position;
    _timer?.cancel();
    _timer = Timer(Duration(milliseconds: 500 << _attempts++), retry);
    return true;
  }
}
