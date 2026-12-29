import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

/// Pins can predate the oldest loaded page. Watch by id rather than paging
/// through the room history just to render the banner or list.
class RoomPins extends ChangeNotifier {
  RoomPins(this._watch);

  final Stream<List<ChatMessage>> Function(List<String>) _watch;
  final _subscriptions = <StreamSubscription<List<ChatMessage>>>[];
  final _messages = <String, ChatMessage>{};
  List<String> _ids = const [];
  DateTime? _cutoff;
  int _revision = 0;
  Timer? _expiry;
  int _pending = 0;
  bool _enabled = false;
  bool failed = false;
  bool get loading => _pending > 0;
  List<ChatMessage> messages = const [];
  ChatMessage? find(String id) => _messages[id];

  void sync(List<String> ids, DateTime? cutoff, {required bool active}) {
    final changed =
        !const ListEquality<String>().equals(ids, _ids) || cutoff != _cutoff;
    if (!changed && active == _enabled) return;
    _cancel();
    _enabled = active;
    _ids = ids;
    _cutoff = cutoff;
    if (changed) {
      _messages.removeWhere((id, row) => !ids.contains(id) || !_visible(row));
      _publish();
    }
    if (active) _start();
  }

  bool _visible(ChatMessage row) =>
      !row.deleted &&
      !row.isExpired &&
      (_cutoff == null || row.createdAt?.isAfter(_cutoff!) == true);

  void _start() {
    final revision = _revision;
    failed = false;
    for (final ids in _ids.slices(30)) {
      var received = false;
      _pending++;
      _subscriptions.add(
        _watch(ids).listen(
          (rows) {
            if (_revision != revision) return;
            if (!received) _pending--;
            received = true;
            for (final id in ids) {
              _messages.remove(id);
            }
            for (final row in rows) {
              if (_visible(row)) _messages[row.id] = row;
            }
            _publish();
          },
          onError: (Object error) {
            if (_revision != revision) return;
            Logs.messages.log(
              'Pinned messages unavailable: ${error.runtimeType}',
            );
            if (!received) _pending--;
            received = true;
            failed = true;
            notifyListeners();
          },
        ),
      );
    }
  }

  void retry() {
    if (!_enabled) return;
    _cancel();
    _start();
    notifyListeners();
  }

  void _publish() {
    _expiry?.cancel();
    _messages.removeWhere((_, row) => !_visible(row));
    DateTime? earliest;
    for (final message in _messages.values) {
      final expiry = message.expiresAt;
      if (expiry != null && (earliest == null || expiry.isBefore(earliest)))
        earliest = expiry;
    }
    if (earliest != null)
      _expiry = Timer(earliest.difference(DateTime.now()), _publish);
    messages = [
      for (final id in _ids)
        if (_messages[id] case final row?) row,
    ];
    notifyListeners();
  }

  void _cancel() {
    _revision++;
    for (final subscription in _subscriptions) {
      subscription.cancel();
    }
    _subscriptions.clear();
    _pending = 0;
  }

  @override
  void dispose() {
    _cancel();
    _expiry?.cancel();
    super.dispose();
  }
}
