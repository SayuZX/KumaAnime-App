import 'dart:async';

typedef _Scope = ({int generation, bool dataSaver});
typedef _Key = (String, bool);
typedef _Entry = ({Object? value, DateTime expires});

/// One in-memory LRU for Music responses, never playback media or library data.
class MusicMetadataCache {
  final _entries = <_Key, _Entry>{};
  final _pending = <_Key, Future<Object?>>{};
  int _maxEntries = 96;
  _Scope _current = (generation: 0, dataSaver: false);

  _Scope get _scope => Zone.current[this] as _Scope? ?? _current;
  bool get dataSaver => _scope.dataSaver;
  bool get isCurrent => _scope.generation == _current.generation;

  int get length {
    _expire();
    return _entries.length;
  }

  void configure({required int maxEntries, required bool dataSaver}) {
    if (maxEntries < 1) throw ArgumentError.value(maxEntries, 'maxEntries');
    _current = (generation: _current.generation, dataSaver: dataSaver);
    if (_maxEntries == maxEntries) return;
    _maxEntries = maxEntries;
    _trim();
  }

  void clear() {
    _current = (
      generation: _current.generation + 1,
      dataSaver: _current.dataSaver,
    );
    _entries.clear();
    _pending.clear();
  }

  void _expire() {
    final now = DateTime.now();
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
  Future<T> request<T>(Future<T> Function() load) => Zone.current[this] != null
      ? load()
      : runZoned(load, zoneValues: {this: _current});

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
    if (pending != null) return await pending as T;
    // A failed refresh must not evict the last unexpired result.
    if (!refresh) {
      final cached = _entries.remove(id);
      if (cached != null && DateTime.now().isBefore(cached.expires)) {
        _entries[id] = cached;
        return cached.value as T;
      }
    }

    final future = request(load);
    _pending[id] = future;
    try {
      final value = await future;
      if (identical(_pending[id], future) &&
          (shouldCache?.call(value) ?? true)) {
        if (refresh) _entries.remove(id);
        _entries[id] = (value: value, expires: DateTime.now().add(ttl));
        _trim();
      }
      return value;
    } finally {
      if (identical(_pending[id], future)) _pending.remove(id);
    }
  }
}
