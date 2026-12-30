import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/badge_registry.dart';
import '../repositories/badge_repository.dart';

class _Row extends ValueNotifier<List<String>> {
  _Row(this.uid, this.onWatch) : super(const []);

  final String uid;
  final void Function(_Row) onWatch;
  bool get visible => hasListeners;
  int expires = 0;
  bool queued = false;

  @override
  void addListener(VoidCallback listener) {
    final first = !hasListeners;
    super.addListener(listener);
    if (first) onWatch(this);
  }

  void show(List<String> ids) {
    if (!listEquals(value, ids)) value = ids;
  }
}

/// One audience-scoped cache and one revision stream for all visible profiles.
/// Keep listenables stable across sign-out so mounted chat cells lose old data.
class BadgeRows {
  BadgeRows(this._repository, this._registry);

  static final _uid = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _empty = ValueNotifier<List<String>>(const []);
  static const _capacity = 256;
  static const _ttl = Duration(minutes: 2);
  final BadgeRepository _repository;
  final BadgeRegistry _registry;
  final _rows = <String, _Row>{};
  final _pending = <_Row>{};
  final _clock = Stopwatch()..start();
  StreamSubscription<Object?>? _watch;
  Timer? _flush, _revision;
  String? _owner;
  List<String> _equipped = const [];
  int _generation = 0;
  bool _busy = false, _active = true;

  ValueListenable<List<String>> watchRow(String uid) {
    if (!_uid.hasMatch(uid) || uid == 'constructor' || uid == 'prototype' ||
        (uid.startsWith('__') && uid.endsWith('__'))) {
      return _empty;
    }
    var row = _rows[uid];
    if (row == null) {
      if (_rows.length >= _capacity) {
        final inactive = _rows.values.where((r) => !r.visible && !r.queued).firstOrNull;
        if (inactive != null) _rows.remove(inactive.uid);
      }
      row = _rows[uid] = _Row(uid, _enqueue);
    }
    _enqueue(row);
    return row;
  }

  void bind(String? owner) {
    if (_owner == owner) return;
    _owner = owner;
    _equipped = const [];
    _reset(clear: true);
  }

  void setActive(bool active) {
    if (_active == active) return;
    _active = active;
    _reset(clear: true);
  }

  void updateSelf(List<String> ids) {
    _equipped = ids;
    if (_active) _rows[_owner]?.show(ids);
  }

  void _reset({required bool clear}) {
    _generation++;
    _flush?.cancel();
    _flush = null;
    _revision?.cancel();
    _busy = false;
    _pending.clear();
    if (clear) {
      _watch?.cancel();
      _watch = null;
    }
    for (final row in _rows.values) {
      row.queued = false;
      row.expires = 0;
      if (clear || !row.visible) row.show(const []);
      if (row.visible) _enqueue(row);
    }
  }

  void _enqueue(_Row row) {
    if (!_active || _owner == null) return;
    if (row.uid == _owner) {
      row.show(_equipped);
      return;
    }
    if (row.queued || row.expires > _clock.elapsedMilliseconds) return;
    if (!row.visible) row.show(const []);
    row.queued = true;
    _pending.add(row);
    if (!_busy) _flush ??= Timer(const Duration(milliseconds: 32), _drain);
  }

  void _observe() {
    if (_watch != null) return;
    _watch = _repository.rowRevisions().listen(
      (_) {
        _revision?.cancel();
        _revision = Timer(const Duration(milliseconds: 300), () => _reset(clear: false));
      },
      onError: (Object error) {
        _watch = null;
        _generation++;
        _busy = false;
        _pending.clear();
        for (final row in _rows.values) {
          row.queued = false;
          row.expires = 0;
          if (row.uid != _owner) row.show(const []);
        }
      },
      cancelOnError: true,
    );
  }

  Future<void> _drain() async {
    _flush = null;
    final owner = _owner;
    if (!_active || owner == null || _pending.isEmpty) return;
    _observe();
    _busy = true;
    final generation = _generation;
    while (_pending.isNotEmpty) {
      final batch = _pending.take(40).toList(growable: false);
      _pending.removeAll(batch);
      Map? rows;
      try {
        final response = await _repository.request(owner, 'badgeRows', {
          'uids': [for (final row in batch) row.uid],
        });
        if (response['rows'] is Map) rows = response['rows'] as Map;
      } on Exception {
        // Fail closed. No client profile field substitutes for authorization.
      }
      if (generation != _generation) return;
      final expires = _clock.elapsedMilliseconds +
          (rows == null ? 10000 : _ttl.inMilliseconds);
      for (final row in batch) {
        row.queued = false;
        row.expires = expires;
        row.show(_decodeRow(rows?[row.uid]));
      }
    }
    _busy = false;
  }

  List<String> _decodeRow(Object? raw) {
    if (raw is! List || raw.isEmpty || raw.length > BadgeRegistry.maxFeaturedBadges) {
      return const [];
    }
    final ids = <String>{};
    for (final value in raw) {
      if (value is! String) return const [];
      final entry = _registry.byId(value);
      if (entry != null) ids.add(entry.id);
    }
    return List.unmodifiable(ids);
  }

  void invalidate() => _reset(clear: false);

  void dispose() {
    _active = false;
    _reset(clear: true);
    _rows.clear();
  }
}
