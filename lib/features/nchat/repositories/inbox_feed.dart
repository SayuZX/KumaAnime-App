import 'dart:async';

import 'package:kumaanime/core/messages/messageModels.dart';

/// The dock, notification host, folders and inbox share a single subscription.
/// A late listener needs the current snapshot even if no more messages arrive.
final class InboxFeed {
  InboxFeed(this.owner, this._source);

  final String owner;
  final Stream<List<Conversation>> Function() _source;
  final _listeners = <MultiStreamController<List<Conversation>>>{};
  StreamSubscription<List<Conversation>>? _subscription;
  List<Conversation>? _last;
  bool _closed = false;
  bool get closed => _closed;

  Stream<List<Conversation>> watch() => Stream.multi((out) {
    if (_closed) {
      out.close();
      return;
    }
    _listeners.add(out);
    if (_last case final rows?) out.add(rows);
    out.onCancel = () async {
      _listeners.remove(out);
      if (_listeners.isEmpty) await close();
    };
    _subscription ??= _source().listen(
      (rows) {
        _last = rows;
        for (final listener in _listeners) {
          listener.add(rows);
        }
      },
      onError: (Object error, StackTrace trace) {
        for (final listener in _listeners) {
          listener.addError(error, trace);
        }
        unawaited(close());
      },
      onDone: close,
    );
  });

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _last = null;
    while (_listeners.isNotEmpty) {
      final listener = _listeners.first;
      _listeners.remove(listener);
      listener.close();
    }
    await _subscription?.cancel();
    _subscription = null;
  }
}
