import 'dart:async';

import 'package:http/http.dart' as http;

typedef _Scope = ({int generation, bool dataSaver, Future<void>? abort});
typedef _Key = (String, bool);
typedef _Entry = ({Object? value, DateTime expires});

class _Load {
  _Load({required bool cancellable})
    : stop = cancellable ? Completer<void>() : null;

  final Completer<void>? stop;
  late final Future<Object?> future;
  int listeners = 0;
  bool finished = false;
}

/// One in-memory LRU for public metadata, never media or account responses.
class MusicMetadataCache {
  MusicMetadataCache({DateTime Function()? now}) : _now = now ?? DateTime.now;

  final DateTime Function() _now;
  final _entries = <_Key, _Entry>{};
  final _pending = <_Key, _Load>{};
  int _maxEntries = 96;
  _Scope _current = (generation: 0, dataSaver: false, abort: null);

  _Scope get _scope => Zone.current[this] as _Scope? ?? _current;
  bool get dataSaver => _scope.dataSaver;
  Future<void>? get abortTrigger => _scope.abort;
  bool get isCurrent => _scope.generation == _current.generation;

  int get length {
    _expire();
    return _entries.length;
  }

  void configure({required int maxEntries, required bool dataSaver}) {
    if (maxEntries < 1) throw ArgumentError.value(maxEntries, 'maxEntries');
    _current = (
      generation: _current.generation,
      dataSaver: dataSaver,
      abort: null,
    );
    if (_maxEntries == maxEntries) return;
    _maxEntries = maxEntries;
    _trim();
  }

  void clear() {
    _current = (
      generation: _current.generation + 1,
      dataSaver: _current.dataSaver,
      abort: null,
    );
    _entries.clear();
    _pending.clear();
  }

  void _expire() {
    final now = _now();
    _entries.removeWhere((_, entry) => !now.isBefore(entry.expires));
  }

  void _trim() {
    if (_entries.length <= _maxEntries) return;
    _expire();
    while (_entries.length > _maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Keep one policy across async boundaries, including secondary requests
  /// (e.g. search -> videos). Pre-clear callers still receive their results,
  /// but cannot join, invalidate or populate the next generation's cache.
  Future<T> request<T>(
    Future<T> Function() load, {
    Future<void>? abortTrigger,
  }) {
    if (abortTrigger == null && Zone.current[this] != null) return load();
    final current = _scope;
    return runZoned(
      load,
      zoneValues: {
        this: (
          generation: current.generation,
          dataSaver: current.dataSaver,
          abort: abortTrigger,
        ),
      },
    );
  }

  Future<T> getOrLoad<T>(
    String key,
    Future<T> Function() load, {
    Duration ttl = const Duration(minutes: 5),
    bool refresh = false,
    bool variesByDataSaver = true,
    bool Function(T value)? shouldCache,
  }) async {
    if (!isCurrent) return load();
    final id = (key, variesByDataSaver && dataSaver);
    final pending = _pending[id];
    if (pending != null) return _join<T>(id, pending);
    // A failed refresh must not evict the last unexpired result.
    if (!refresh) {
      final cached = _entries.remove(id);
      if (cached != null && _now().isBefore(cached.expires)) {
        _entries[id] = cached;
        return cached.value as T;
      }
    }

    final flight = _Load(cancellable: abortTrigger != null);
    _pending[id] = flight;
    Future<T> populate() async {
      try {
        final value = await load();
        if (identical(_pending[id], flight) &&
            ttl > Duration.zero &&
            (shouldCache?.call(value) ?? true)) {
          if (refresh) _entries.remove(id);
          const maximumAge = Duration(days: 30);
          _entries[id] = (
            value: value,
            expires: _now().add(ttl > maximumAge ? maximumAge : ttl),
          );
          _trim();
        }
        return value;
      } finally {
        flight.finished = true;
        if (identical(_pending[id], flight)) _pending.remove(id);
      }
    }

    flight.future = request(populate, abortTrigger: flight.stop?.future);
    return _join<T>(id, flight);
  }

  // Cancelling one search must not interrupt another listener sharing a page.
  Future<T> _join<T>(_Key id, _Load flight) {
    final result = flight.future as Future<T>;
    final abort = abortTrigger;
    flight.listeners++;
    if (abort == null) return result;
    return Future.any([
      result,
      abort.then<T>((_) {
        if (!flight.finished && --flight.listeners == 0) {
          if (identical(_pending[id], flight)) _pending.remove(id);
          flight.stop!.complete();
        }
        throw http.RequestAbortedException();
      }),
    ]);
  }
}
