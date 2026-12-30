import 'dart:async';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

typedef ChatCursor = ({DateTime time, String id});
typedef ChatWindow = Stream<ChatPage> Function(
  ChatCursor? after,
  ChatCursor? through,
);

class ChatPage {
  const ChatPage(this.rows, {required this.fromCache, this.pending = false});
  final List<ChatMessage> rows;
  final bool fromCache;
  final bool pending;
}

/// Each page owns a disjoint (after, through] interval in descending query
/// order. Pinning the oldest cursor keeps inserts from evicting the 30th row.
class ChatTimeline extends ChangeNotifier {
  ChatTimeline({
    required this.owner,
    required this.watch,
    this.clearedAt,
    this.older,
  });
  final Future<List<ChatMessage>> Function(ChatCursor)? older;
  List<ChatMessage> _restored = const [];
  bool _reading = false;
  bool _exhausted = false;
  bool _live = false;
  bool _confirmedEmpty = false;

  /// A partial cache, pending write or hidden full page cannot prove emptiness.
  /// Keep a previously settled result across a reconnect until the next page.
  bool get confirmedEmpty => _confirmedEmpty && messages.isEmpty;

  static const pageSize = 30;
  final String owner;
  final ChatWindow watch;
  final DateTime? clearedAt;
  final _pages = <List<ChatMessage>>[];
  final _subscriptions = <int, StreamSubscription<ChatPage>>{};
  final _indices = <String, int>{};
  final _hidden = <String>{};
  bool hidden(String id) => _hidden.contains(id);
  List<ChatMessage> messages = const [];
  int? indexOf(String id) => _indices[id];
  ChatMessage? find(String id) {
    final index = indexOf(id);
    return index == null ? null : messages[index];
  }

  ChatCursor? _cursor;
  bool loaded = false;
  bool loading = false;
  bool hasMore = true;
  bool fromCache = true;
  Object? failure;
  bool _disposed = false;
  int _generation = 0;
  bool _received = false;
  Timer? _expiry;
  final _errors = <int, Object>{};

  static bool _unchanged(ChatMessage old, ChatMessage row) {
    if (identical(old, row)) return true;
    const deep = DeepCollectionEquality();
    return old.id == row.id &&
        old.senderId == row.senderId &&
        old.type == row.type &&
        old.createdAt == row.createdAt &&
        old.expiresAt == row.expiresAt &&
        old.deleted == row.deleted &&
        old.edited == row.edited &&
        old.text == row.text &&
        old.mediaUrl == row.mediaUrl &&
        old.replyToId == row.replyToId &&
        old.replyPreview == row.replyPreview &&
        deep.equals(old.reactions, row.reactions) &&
        deep.equals(old.hiddenFor, row.hiddenFor) &&
        deep.equals(old.extras, row.extras);
  }

  void start({Future<List<ChatMessage>>? cached}) {
    final generation = ++_generation;
    for (final sub in _subscriptions.values) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    _pages.clear();
    _errors.clear();
    fromCache = true;
    _received = false;
    _reading = _exhausted = _live = false;
    _restored = const [];
    failure = null;
    _cursor = null;
    hasMore = true;
    loading = false;
    if (cached != null) {
      cached.then(
        (rows) {
          if (_disposed || _live || generation != _generation || rows.isEmpty)
            return;
          _restored = rows;
          _publish(_combined());
        },
        onError: (Object error) {
          debugPrint('Chat cache unavailable: ${error.runtimeType}');
        },
      );
    }
    loadMore();
  }

  Iterable<ChatMessage> _combined() {
    final recent = _pages.expand((rows) => rows);
    if (_live || _restored.isEmpty) return recent;
    final seen = recent.map((row) => row.id).toSet();
    return recent.followedBy(_restored.where((row) => !seen.contains(row.id)));
  }

  Future<void> _readOlder(ChatCursor cursor, int generation) async {
    _reading = true;
    try {
      final page = await older!(cursor);
      if (_disposed || generation != _generation || _live) return;
      _exhausted = page.length < pageSize;
      if (page.isEmpty) return;
      _restored = [..._restored, ...page];
      _publish(_combined());
    } on Object catch (error) {
      debugPrint('Offline chat page unavailable: ${error.runtimeType}');
    } finally {
      if (generation == _generation) _reading = false;
    }
  }

  void loadMore() {
    if (!_disposed &&
        !_live &&
        _pages.isNotEmpty &&
        older != null &&
        !_reading &&
        !_exhausted &&
        _restored.isNotEmpty) {
      final last = _restored.last;
      if (last.createdAt != null)
        unawaited(
          _readOlder((time: last.createdAt!, id: last.id), _generation),
        );
      return;
    }
    if (_disposed || loading || !hasMore || failure != null) return;
    loading = true;
    final page = _pages.length;
    _pages.add(const []);
    _listen(page, _cursor, null, _generation);
    if (page > 0) notifyListeners();
  }

  void _listen(
    int index,
    ChatCursor? after,
    ChatCursor? through,
    int generation,
  ) {
    final previous = _subscriptions.remove(index);
    if (previous != null) unawaited(previous.cancel());
    _subscriptions[index] = watch(after, through).listen(
      (page) {
        if (_disposed || generation != _generation) return;
        final rows = page.rows;
        final settled = !page.fromCache && !page.pending;
        if (settled && _errors.remove(index) != null) {
          failure = _errors.values.firstOrNull;
        }
        if (index == 0) {
          fromCache = page.fromCache;
          if (settled) {
            _live = true;
            _restored = const [];
          }
        }
        // A cache-only snapshot can be incomplete, especially after reconnect.
        if (!settled && rows.isEmpty) return;
        if (through == null && settled && index == _pages.length - 1) {
          loading = false;
          hasMore = rows.length == pageSize && rows.last.createdAt != null;
          if (hasMore) {
            _cursor = (time: rows.last.createdAt!, id: rows.last.id);
            _listen(index, after, _cursor, generation);
          }
        }
        _received = true;
        _pages[index] = [
          for (final row in rows)
            if (find(row.id) case final old? when _unchanged(old, row))
              old
            else
              row,
        ];
        _publish(_combined());
      },
      onError: (Object error) {
        if (_disposed || generation != _generation) return;
        _errors[index] = error;
        failure = error;
        loading = false;
        notifyListeners();
      },
    );
  }

  void _publish(Iterable<ChatMessage> rows) {
    _indices.clear();
    _hidden.clear();
    final next = <ChatMessage>[];
    DateTime? earliest;
    for (final message in rows) {
      if (message.isHiddenFor(owner) ||
          (clearedAt != null &&
              message.createdAt != null &&
              !message.createdAt!.isAfter(clearedAt!))) {
        _hidden.add(message.id);
        continue;
      }
      if (_indices.containsKey(message.id)) continue;
      final expiry = message.expiresAt;
      if (expiry != null && (earliest == null || expiry.isBefore(earliest)))
        earliest = expiry;
      _indices[message.id] = next.length;
      next.add(message);
    }
    _expiry?.cancel();
    if (earliest != null) {
      _expiry = Timer(earliest.difference(DateTime.now()), () {
        if (!_disposed)
          _publish(_pages.isEmpty || !_received ? messages : _combined());
      });
    }
    if (next.isNotEmpty) {
      _confirmedEmpty = false;
    } else if (_live && !loading && !hasMore && failure == null) {
      _confirmedEmpty = true;
    }
    messages = next;
    loaded = true;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _expiry?.cancel();
    for (final sub in _subscriptions.values) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    super.dispose();
  }
}
