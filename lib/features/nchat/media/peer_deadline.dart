import 'dart:async';

/// A single direct attempt. Only the foreground operation waits on this lease;
/// expiry must not wait for an outstanding HTTP request or native method call.
final class PeerDeadline {
  PeerDeadline(this._active) {
    _timer = Timer(handshake, stop);
    _poll = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!_active()) stop();
    });
  }

  static const handshake = Duration(seconds: 12);
  static const _stall = Duration(seconds: 10);
  static const _receipt = Duration(seconds: 20);
  static const _maximum = Duration(minutes: 2);

  final bool Function() _active;
  late Timer _timer;
  late final Timer _poll;
  Timer? _limit;
  Completer<Never>? _interruption;
  bool _stopped = false;

  bool get active => !_stopped && _active();

  void check() {
    if (!active) throw StateError('peer_stopped');
  }

  void connected() {
    check();
    _limit = Timer(_maximum, stop);
    advanced();
  }

  void advanced() => _reset(_stall);
  void confirming() => _reset(_receipt);

  void _reset(Duration duration) {
    check();
    _timer.cancel();
    _timer = Timer(duration, stop);
  }

  Future<T> wait<T>(Future<T> Function() operation) async {
    check();
    assert(_interruption == null);
    final interruption = _interruption = Completer<Never>();
    try {
      final value = await Future.any<T>([
        Future.sync(operation),
        interruption.future,
      ]);
      check();
      return value;
    } finally {
      _interruption = null;
    }
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    _timer.cancel();
    _poll.cancel();
    _limit?.cancel();
    _interruption?.completeError(StateError('peer_stopped'));
  }
}
