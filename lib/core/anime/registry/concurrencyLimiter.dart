import 'dart:async';
import 'dart:collection';

/// Bounded asynchronous semaphore limiting concurrent network/scraping tasks.
class ConcurrencyLimiter {
  ConcurrencyLimiter({this.maxConcurrent = 4})
      : assert(maxConcurrent > 0, 'maxConcurrent must be > 0');

  final int maxConcurrent;
  int _active = 0;
  final Queue<Completer<void>> _waiters = Queue<Completer<void>>();

  int get activeCount => _active;
  int get pendingCount => _waiters.length;

  Future<T> run<T>(Future<T> Function() action) async {
    await _acquire();
    try {
      return await action();
    } finally {
      _release();
    }
  }

  /// Maps [items] concurrently with at most [maxConcurrent] in-flight calls,
  /// preserving output order.
  Future<List<R>> mapBounded<T, R>(
    Iterable<T> items,
    Future<R> Function(T item) transform,
  ) {
    return Future.wait(items.map((item) => run(() => transform(item))));
  }

  Future<void> _acquire() {
    if (_active < maxConcurrent) {
      _active++;
      return Future<void>.value();
    }
    final completer = Completer<void>();
    _waiters.addLast(completer);
    return completer.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      final next = _waiters.removeFirst();
      next.complete();
    } else {
      _active = (_active - 1).clamp(0, maxConcurrent);
    }
  }
}
