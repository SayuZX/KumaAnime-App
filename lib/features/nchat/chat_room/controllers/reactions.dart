import 'dart:async';

import 'package:flutter/foundation.dart';

typedef Reactions = Map<String, List<String>>;

/// Keeps the local user's intent separate from live reactions by other users.
/// Remote toggles are serialized: a second tap may supersede an in-flight tap.
class ReactionController extends ChangeNotifier {
  ReactionController(this.uid, this.send);
  final String uid;
  final Future<bool> Function(String emoji) send;
  bool _disposed = false;
  bool _sending = false;
  bool get observed => hasListeners;
  bool get pending => _sending || _intent != null;

  String? _intent;
  String _remote = '';
  String _accepted = '';
  int _revision = 0;
  Timer? _reconcile;

  String _mine(Reactions values) {
    for (final entry in values.entries) {
      if (entry.value.contains(uid)) return entry.key;
    }
    return '';
  }

  void sync(Reactions snapshot) {
    _remote = _mine(snapshot);
    if (_sending) return;
    if (_intent == null || _remote == _intent) {
      _reconcile?.cancel();
      _intent = null;
      _accepted = _remote;
    }
  }

  Reactions visible(Reactions snapshot) {
    final intent = _intent;
    if (intent == null) return snapshot;
    final result = <String, List<String>>{};
    for (final entry in snapshot.entries) {
      final users = entry.value;
      final next = users.contains(uid)
          ? users.where((id) => id != uid).toList()
          : users;
      if (next.isNotEmpty) result[entry.key] = next;
    }
    if (intent.isNotEmpty) result[intent] = [...?result[intent], uid];
    return result;
  }

  Future<void> toggle(String emoji) async {
    if (_disposed || emoji.isEmpty) return;
    _reconcile?.cancel();
    _revision++;
    _intent = (_intent ?? _remote) == emoji ? '' : emoji;
    notifyListeners();
    if (_sending) return;
    _sending = true;
    try {
      while (!_disposed && _accepted != _intent) {
        final revision = _revision;
        final target = _intent!;
        final ok = await send(target.isEmpty ? _accepted : target);
        if (_disposed) return;
        if (ok) {
          _accepted = target;
        } else if (_revision == revision) {
          _intent = _accepted;
          break;
        }
      }
    } finally {
      _sending = false;
      if (!_disposed) {
        if (_intent == _remote) {
          _intent = null;
        } else {
          _reconcile = Timer(const Duration(seconds: 10), () {
            _intent = null;
            _accepted = _remote;
            notifyListeners();
          });
        }
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _reconcile?.cancel();
    super.dispose();
  }
}
