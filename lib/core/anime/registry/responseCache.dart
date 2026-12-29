import 'dart:async';
import 'dart:collection';

class _CacheEntry<T> {
  final T value;
  final DateTime expiresAt;

  const _CacheEntry(this.value, this.expiresAt);

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

/// TTL + LRU in-memory cache with in-flight request deduplication.
class ResponseCache {
  ResponseCache({this.maxEntries = 128}) : assert(maxEntries > 0);

  final int maxEntries;
  final LinkedHashMap<String, _CacheEntry<dynamic>> _entries =
      LinkedHashMap<String, _CacheEntry<dynamic>>();
  final Map<String, Future<dynamic>> _inflight = <String, Future<dynamic>>{};

  int _hits = 0;
  int _misses = 0;

  int get hits => _hits;
  int get misses => _misses;
  int get length => _entries.length;

  T? get<T>(String key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    if (entry.isExpired) return null;
    _entries[key] = entry;
    _hits++;
    return entry.value as T;
  }

  void set<T>(String key, T value, Duration ttl) {
    _entries.remove(key);
    _entries[key] = _CacheEntry<T>(value, DateTime.now().add(ttl));
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  Future<T> getOrLoad<T>(
    String key,
    Future<T> Function() loader, {
    Duration ttl = const Duration(minutes: 5),
    bool forceRefresh = false,
    bool Function(T value)? shouldCache,
  }) async {
    if (!forceRefresh) {
      final cached = get<T>(key);
      if (cached != null) return cached;
      final existing = _inflight[key];
      if (existing != null) return await existing as T;
    }

    _misses++;
    final pending = Completer<T>();
    _inflight[key] = pending.future;
    try {
      final value = await loader();
      // A forced refresh may have superseded this load while it was pending.
      if ((shouldCache == null || shouldCache(value)) && identical(_inflight[key], pending.future)) {
        set<T>(key, value, ttl);
      }
      pending.complete(value);
    } catch (error, stack) {
      pending.completeError(error, stack);
    } finally {
      if (identical(_inflight[key], pending.future)) {
        _inflight.remove(key);
      }
    }
    return pending.future;
  }

  void invalidate(String key) => _entries.remove(key);

  void invalidatePrefix(String prefix) {
    _entries.removeWhere((key, _) => key.startsWith(prefix));
  }

  void clear() {
    _entries.clear();
  }
}
