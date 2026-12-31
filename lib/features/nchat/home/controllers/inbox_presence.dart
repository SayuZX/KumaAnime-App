import 'dart:async';

import 'package:collection/collection.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/social/socialService.dart';

typedef _Cards = Map<String, Map<String, String>>;
typedef _Listener = void Function(DateTime? until);

/// One account-scoped query for the rows mounted by the sliver, including
/// its small scroll cache. Incoming and outgoing animated rows can overlap.
final class InboxPresence {
  InboxPresence(this._watch, this._onCards);

  final Stream<_Cards> Function(List<String>) _watch;
  final void Function(_Cards) _onCards;
  final _listeners = <String, Set<_Listener>>{};
  final _until = <String, DateTime?>{};
  final _batches = <int, List<String>>{};
  final _subscriptions = <int, StreamSubscription<_Cards>>{};
  Timer? _debounce;
  bool _closed = false;
  bool _suspended = false;

  bool contains(String id) => _listeners.containsKey(id);

  DateTime? attach(String id, _Listener listener) {
    if (_closed || !SocialService.validProfileUid(id)) return null;
    final listeners = _listeners.putIfAbsent(id, () => {});
    if (listeners.add(listener) && listeners.length == 1) _schedule();
    return _until[id];
  }

  void detach(String id, _Listener listener) {
    final listeners = _listeners[id];
    if (listeners == null || !listeners.remove(listener) || listeners.isNotEmpty) {
      return;
    }
    _listeners.remove(id);
    _schedule();
  }

  void _schedule() {
    if (_closed || _suspended) return;
    _debounce?.cancel();
    // Coalesce churn during a fling instead of opening a query per cell.
    _debounce = Timer(
      _listeners.isEmpty ? Duration.zero : const Duration(milliseconds: 90),
      _sync,
    );
  }

  void _sync() {
    _until.removeWhere((id, _) => !contains(id));
    final ids = _listeners.keys.toList()..sort();
    final batches = ids.slices(30).toList();
    for (final index in _batches.keys.toList()) {
      if (index < batches.length &&
          const ListEquality<String>().equals(_batches[index], batches[index])) continue;
      _batches.remove(index);
      unawaited(_subscriptions.remove(index)?.cancel());
    }
    for (final (index, batch) in batches.indexed) {
      if (_batches.containsKey(index)) continue;
      _batches[index] = batch;
      _subscriptions[index] = _watch(batch).listen(
        (cards) {
          if (!identical(_batches[index], batch)) return;
          final active = <String, Map<String, String>>{};
          for (final id in batch) {
            if (!contains(id)) continue;
            final card = cards[id];
            active[id] = card ?? {'uid': id, 'nickname': id};
            final raw = card?['onlineUntil'];
            _publish(id, raw == null || raw.isEmpty ? null : DateTime.tryParse(raw));
          }
          if (active.isNotEmpty) _onCards(active);
        },
        onError: (Object error) {
          if (!identical(_batches[index], batch)) return;
          for (final id in batch) {
            _publish(id, null);
          }
          if (error is FirebaseException &&
              const {'permission-denied', 'unauthenticated'}.contains(error.code)) {
            _onCards({
              for (final id in batch)
                if (contains(id)) id: {'uid': id, 'nickname': id},
            });
          }
        },
      );
    }
  }

  void _publish(String id, DateTime? until) {
    final listeners = _listeners[id];
    if (listeners == null || _until.containsKey(id) && _until[id] == until) {
      return;
    }
    _until[id] = until;
    for (final listener in listeners) {
      listener(until);
    }
  }

  void suspend() {
    _suspended = true;
    _debounce?.cancel();
    _until.clear();
    _batches.clear();
    for (final subscription in _subscriptions.values) {
      unawaited(subscription.cancel());
    }
    _subscriptions.clear();
  }

  void resume() {
    if (!_suspended || _closed) return;
    _suspended = false;
    if (_listeners.isNotEmpty) _schedule();
  }

  void dispose() {
    _closed = true;
    _listeners.clear();
    suspend();
  }
}
