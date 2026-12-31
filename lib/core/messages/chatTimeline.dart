import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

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

ChatCursor? _cursor(ChatMessage? row) {
  if (row == null || row.createdAt == null) return null;
  return (time: row.createdAt!, id: row.id);
}

int _order(ChatCursor? a, ChatCursor? b, bool ascending) {
  if (a == null) return b == null ? 0 : -1;
  if (b == null) return 1;
  final time = a.time.compareTo(b.time);
  final result = time == 0 ? a.id.compareTo(b.id) : time;
  return ascending ? result : -result;
}

/// A raw interval is (after, through]. Hidden rows still delimit a query.
class _Window {
  _Window(this.after, [this.through]);
  final ChatCursor? after;
  ChatCursor? through;
  List<ChatMessage> raw = const [];
  List<ChatMessage> visible = const [];
  DateTime? expiry;
  bool settled = false;
}

typedef _Chunk = ({ChatCursor? after, List<ChatMessage> rows, int incoming});

/// Persistent AVL index. A snapshot owns only its changed page and the path
/// back to the root. Old ListView delegates can still read their own indices.
class _Messages extends ListBase<ChatMessage> {
  _Messages(this.chunk, this.left, this.right)
    : height = 1 + math.max(left?.height ?? 0, right?.height ?? 0),
      _length = (left?.length ?? 0) + chunk.rows.length + (right?.length ?? 0),
      incoming = (left?.incoming ?? 0) + chunk.incoming + (right?.incoming ?? 0);

  final _Chunk chunk;
  final _Messages? left;
  final _Messages? right;
  final int height;
  final int incoming;
  final int _length;
  @override
  int get length => _length;
  @override
  set length(int value) => throw UnsupportedError('Read-only history');
  @override
  void operator []=(int index, ChatMessage value) =>
      throw UnsupportedError('Read-only history');

  int get _balance => (left?.height ?? 0) - (right?.height ?? 0);

  _Messages _rotateRight() {
    final pivot = left!;
    return _Messages(pivot.chunk, pivot.left, _Messages(chunk, pivot.right, right));
  }

  _Messages _rotateLeft() {
    final pivot = right!;
    return _Messages(pivot.chunk, _Messages(chunk, left, pivot.left), pivot.right);
  }

  _Messages put(_Chunk value, bool ascending) {
    final order = _order(value.after, chunk.after, ascending);
    if (order == 0) return _Messages(value, left, right);
    final child = order < 0 ? left : right;
    final next = child?.put(value, ascending) ?? _Messages(value, null, null);
    final node = order < 0
        ? _Messages(chunk, next, right)
        : _Messages(chunk, left, next);
    if (node._balance > 1) {
      return (next._balance < 0 ? _Messages(chunk, next._rotateLeft(), right) : node)
          ._rotateRight();
    }
    if (node._balance < -1) {
      return (next._balance > 0 ? _Messages(chunk, left, next._rotateRight()) : node)
          ._rotateLeft();
    }
    return node;
  }

  int offset(ChatCursor? after, bool ascending) {
    final order = _order(after, chunk.after, ascending);
    if (order < 0) return left!.offset(after, ascending);
    final start = left?.length ?? 0;
    if (order == 0) return start;
    return start + chunk.rows.length + right!.offset(after, ascending);
  }

  @override
  ChatMessage operator [](int index) {
    RangeError.checkValidIndex(index, this);
    var node = this;
    while (true) {
      final start = node.left?.length ?? 0;
      if (index < start) {
        node = node.left!;
      } else {
        index -= start;
        if (index < node.chunk.rows.length) return node.chunk.rows[index];
        index -= node.chunk.rows.length;
        node = node.right!;
      }
    }
  }

  String unread(int count, String owner) {
    final before = left?.incoming ?? 0;
    if (count <= before) return left!.unread(count, owner);
    count -= before;
    if (count > chunk.incoming) return right!.unread(count - chunk.incoming, owner);
    for (final row in chunk.rows) {
      if (row.senderId != owner && --count == 0) return row.id;
    }
    throw StateError('Invalid unread count');
  }

  Iterable<ChatMessage> _walk() sync* {
    if (left != null) yield* left!._walk();
    yield* chunk.rows;
    if (right != null) yield* right!._walk();
  }

  @override
  Iterator<ChatMessage> get iterator => _walk().iterator;
}

class ChatTimeline extends ChangeNotifier {
  ChatTimeline({
    required this.owner,
    required this.watch,
    this.clearedAt,
    this.older,
    this.ascending = false,
  });

  static const pageSize = 30;
  static const windowLimit = 4 * pageSize;
  final String owner;
  final ChatWindow watch;
  final DateTime? clearedAt;
  final bool ascending;
  final Future<List<ChatMessage>> Function(ChatCursor)? older;

  final _head = _Window(null);
  late _Window _tail = _head;
  final _subscriptions = <_Window, StreamSubscription<ChatPage>>{};
  final _errors = <_Window, Object>{};
  final _bridges = <_Window>{};
  final _viewport = <_Window>{};
  _Window? _previous;
  final _positions = <String, (_Window, int)>{};
  final _expiries = SplayTreeMap<DateTime, Set<_Window>>();
  Timer? _expiry;
  DateTime? _nextExpiry;
  _Messages? _root;
  List<ChatMessage> messages = const [];
  List<String> _missingReplyIds = const [];
  List<String> get missingReplyIds => _missingReplyIds;
  List<ChatMessage> _cachedHead = const [];
  List<ChatMessage> _restored = const [];
  ChatCursor? _offlineCursor;
  final _offlinePages = <_Window>[];
  bool _reading = false;
  bool _live = false;
  bool _disposed = false;
  int _generation = 0;
  bool loaded = false;
  bool _loading = false;
  bool _hasMore = true;
  bool get loading => _loading || _bridges.isNotEmpty && failure == null;
  set loading(bool value) => _loading = value;
  bool get hasMore => _hasMore || _bridges.isNotEmpty;
  set hasMore(bool value) => _hasMore = value;
  bool fromCache = true;
  Object? failure;
  bool _confirmedEmpty = false;

  /// Partial cache, pending writes and hidden full pages cannot prove emptiness.
  bool get confirmedEmpty => _confirmedEmpty && messages.isEmpty;
  bool hidden(String id) => _positions[id]?.$2 == -1;

  int? indexOf(String id) {
    final entry = _positions[id];
    if (entry == null || entry.$2 < 0) return null;
    return _root!.offset(entry.$1.after, ascending) + entry.$2;
  }

  ChatMessage? find(String id) {
    final entry = _positions[id];
    return entry == null || entry.$2 < 0 ? null : entry.$1.visible[entry.$2];
  }

  String firstUnread(int count) {
    final total = _root?.incoming ?? 0;
    if (count <= 0 || total == 0 || _bridges.isNotEmpty || count > total && hasMore) {
      return '';
    }
    return _root!.unread(math.min(total, count), owner);
  }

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
    _errors.clear();
    // An exhausted hidden-only history has no scroll anchor to retain. Start
    // a fresh head so rows unhidden while disconnected are not deduplicated
    // against the previous generation's tombstones.
    if (confirmedEmpty) {
      _live = false;
      _positions.clear();
      _viewport.clear();
      _bridges.clear();
      _previous = null;
      _expiry?.cancel();
      _nextExpiry = null;
      _expiries.clear();
      _head.expiry = null;
      _head.raw = _head.visible = const [];
      _head.through = null;
      _head.settled = false;
      _tail = _head;
      _root = null;
      hasMore = true;
    }
    failure = null;
    fromCache = true;
    _reading = false;
    loading = !_live || !_tail.settled && _tail.through == null;
    if (cached != null) {
      cached.then(
        (rows) {
          if (_disposed || _live || generation != _generation || rows.isEmpty) return;
          _restored = rows;
          _offlineCursor = _cursor(rows.last);
          _showCache();
        },
        onError: (Object error) {
          debugPrint('Chat cache unavailable: ${error.runtimeType}');
        },
      );
    }
    _syncWatches();
  }

  void _showCache() {
    List<ChatMessage> rows;
    if (_cachedHead.isEmpty || _restored.isEmpty) {
      rows = _cachedHead.isEmpty ? _restored : _cachedHead;
    } else {
      final byId = {
        for (final row in _restored) row.id: row,
        for (final row in _cachedHead) row.id: row,
      };
      rows = byId.values.toList(growable: false)
        ..sort((a, b) => _order(_cursor(a), _cursor(b), ascending));
    }
    final changed = _replace(_head, rows);
    if (changed || !loaded) _publish();
  }

  Future<void> _readOlder(ChatCursor cursor, int generation) async {
    _reading = true;
    try {
      final rows = await older!(cursor);
      if (_disposed || generation != _generation || _live) return;
      _offlineCursor = rows.length == pageSize ? _cursor(rows.last) : null;
      if (_offlineCursor == cursor) _offlineCursor = null;
      if (rows.isEmpty) return;
      final page = _Window(cursor);
      if (_replace(page, rows)) {
        _offlinePages.add(page);
        _publish();
      }
    } on Object catch (error) {
      debugPrint('Offline chat page unavailable: ${error.runtimeType}');
    } finally {
      if (generation == _generation) _reading = false;
    }
  }

  void loadMore() {
    if (_disposed) return;
    if (!_live) {
      if (older != null && !_reading && _offlineCursor != null) {
        unawaited(_readOlder(_offlineCursor!, _generation));
      }
      return;
    }
    if (loading || !hasMore || failure != null) return;
    loading = true;
    if (_tail != _head) _previous = _tail;
    _tail = _Window(_tail.through!);
    _syncWatches();
    notifyListeners();
  }

  /// The builder supplies mounted IDs, including the lazy list's cache area.
  /// Watches belong to cursor intervals, not to indices that scroll on insert.
  void watchViewport(Iterable<String> ids) {
    if (_disposed || !_live) return;
    final next = <_Window>{};
    for (final id in ids) {
      final page = _positions[id]?.$1;
      if (page != null && page != _head && page.settled) next.add(page);
    }
    if (setEquals(next, _viewport)) return;
    _viewport
      ..clear()
      ..addAll(next);
    final previousFailure = failure;
    final changed = _syncQuotes();
    _syncWatches();
    if (changed || failure != previousFailure) notifyListeners();
  }

  bool _syncQuotes() {
    final ids = <String>{};
    void collect(_Window page) {
      for (final row in page.visible) {
        final id = row.replyToId;
        if (id.isNotEmpty && !row.deleted && !_positions.containsKey(id)) {
          ids.add(id);
        }
      }
    }
    collect(_head);
    _viewport.forEach(collect);
    if (const IterableEquality<String>().equals(ids, _missingReplyIds)) return false;
    _missingReplyIds = ids.toList(growable: false);
    return true;
  }

  void _cancel(_Window page) {
    final sub = _subscriptions.remove(page);
    if (sub != null) unawaited(sub.cancel());
    if (_errors.remove(page) != null) failure = _errors.values.firstOrNull;
  }

  void _syncWatches() {
    final wanted = {
      _head,
      _tail,
      ?_previous,
      ..._viewport,
      if (_bridges.isNotEmpty) _bridges.first,
    };
    for (final page in _subscriptions.keys.toList(growable: false)) {
      if (!wanted.contains(page)) _cancel(page);
    }
    for (final page in wanted) {
      if (_subscriptions.containsKey(page)) continue;
      final generation = _generation;
      final through = page.through;
      _subscriptions[page] = watch(page.after, through).listen(
        (event) {
          if (_disposed || generation != _generation || through != page.through) return;
          _receive(page, event);
        },
        onError: (Object error) {
          if (_disposed || generation != _generation || through != page.through) return;
          _errors[page] = error;
          failure = error;
          loading = false;
          notifyListeners();
        },
      );
    }
  }

  void _receive(_Window page, ChatPage event) {
    final rows = event.rows;
    final settled = !event.fromCache && !event.pending;
    final oldStatus = (fromCache, loading, hasMore, failure);
    if (page == _head) fromCache = event.fromCache;
    if (!settled) {
      if (!_live && rows.isNotEmpty) {
        _cachedHead = rows;
        _showCache();
      } else if (event.pending && rows.isNotEmpty && _live) {
        // A pending write may overlay a settled document, but a partial
        // snapshot cannot prove that a missing document was deleted.
        final updates = {for (final row in rows) row.id: row};
        final merged = [for (final row in page.raw) updates.remove(row.id) ?? row];
        if (updates.isNotEmpty) {
          merged.addAll(updates.values);
          merged.sort((a, b) => _order(_cursor(a), _cursor(b), ascending));
        }
        if (_replace(page, merged) || oldStatus.$1 != fromCache) _publish();
      } else if (oldStatus.$1 != fromCache && loaded) {
        notifyListeners();
      }
      return;
    }
    if (_errors.remove(page) != null) failure = _errors.values.firstOrNull;
    if (!_live) {
      _live = true;
      _cachedHead = _restored = const [];
      _offlineCursor = null;
      // Retain unchanged cached instances while discarding provisional pages.
      if (_offlinePages.isNotEmpty) {
        for (final older in _offlinePages) {
          for (final row in older.raw) {
            _positions.remove(row.id);
          }
          _setExpiry(older, null);
        }
        _offlinePages.clear();
        _root = null;
      }
    }
    final through = page.through;
    final end = _cursor(rows.lastOrNull);
    final full = through == null && rows.length == pageSize && end != null &&
        _order(page.after, end, ascending) < 0;
    final previousEnd = page.settled ? _cursor(page.raw.lastOrNull) : null;
    final extending = full && previousEnd != null && _order(end, previousEnd, ascending) < 0;
    if (page == _tail && through == null) {
      loading = false;
      hasMore = full && !extending;
    }
    page.settled = true;
    final bridged = _bridges.remove(page);
    final truncated = through != null && rows.length >= windowLimit &&
        end != null && _order(end, through, ascending) < 0;
    final rotate = through != null && page == _head &&
        rows.length >= pageSize * 2 && _cursor(rows[pageSize - 1]) != null;
    final changed = rotate || truncated || extending
        ? _split(page, rows, extending ? previousEnd : through!, truncated || extending)
        : _replace(page, rows);
    if (full && !extending) {
      page.through = end;
      _cancel(page);
    }
    if (full || rotate || truncated || bridged) _syncWatches();
    if (changed || !loaded || oldStatus != (fromCache, loading, hasMore, failure)) {
      _publish();
    }
  }

  /// Split before the live head grows expensive. A capped result only proves
  /// membership through its final cursor. Preserve the known suffix and read
  /// the missing interval serially, even if a burst spans thousands of rows.
  bool _split(_Window page, List<ChatMessage> rows, ChatCursor through, bool gap) {
    final cut = page == _head ? pageSize : rows.length;
    final pivot = _cursor(rows[cut - 1])!;
    final end = _cursor(rows.last)!;
    final previous = page.raw;
    _cancel(page);
    page.through = pivot;
    _replace(page, rows.sublist(0, cut));
    var last = page;
    if (rows.length > cut) {
      last = _Window(pivot, gap ? end : through)..settled = true;
      _replace(last, rows.sublist(cut));
    }
    if (gap) {
      last = _Window(end, through);
      final suffix = [
        for (final row in previous)
          if (_order(_cursor(row), end, ascending) > 0) row,
      ];
      _replace(last, suffix);
      _bridges.add(last);
    }
    if (gap) _viewport.remove(page);
    if (page == _tail) _tail = last;
    return true;
  }

  bool _replace(_Window page, List<ChatMessage> rows, {bool expired = false}) {
    final previous = page.raw;
    var prefix = 0;
    if (!expired && _root != null) {
      final common = math.min(previous.length, rows.length);
      while (prefix < common && _unchanged(previous[prefix], rows[prefix])) {
        prefix++;
      }
      if (prefix == rows.length && prefix == previous.length) return false;
    }
    final raw = <ChatMessage>[];
    List<ChatMessage>? filtered;
    final seen = <String>{};
    var incoming = 0;
    DateTime? earliest;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      if (!seen.add(row.id)) continue;
      final existing = _positions[row.id];
      if (existing != null && existing.$1 != page) continue;
      final old = existing == null || existing.$2 < 0
          ? null
          : page.visible[existing.$2];
      final message = i < prefix
          ? previous[i]
          : old != null && _unchanged(old, row) ? old : row;
      if (message.isHiddenFor(owner) ||
          (clearedAt != null && message.createdAt != null &&
              !message.createdAt!.isAfter(clearedAt!))) {
        filtered ??= List.of(raw);
        raw.add(message);
        continue;
      }
      raw.add(message);
      filtered?.add(message);
      if (message.senderId != owner) incoming++;
      final expiry = message.expiresAt;
      if (expiry != null && (earliest == null || expiry.isBefore(earliest))) earliest = expiry;
    }
    for (final row in previous) {
      _positions.remove(row.id);
    }
    final visible = filtered ?? raw;
    if (filtered != null) {
      for (final row in raw) {
        _positions[row.id] = (page, -1);
      }
    }
    for (var i = 0; i < visible.length; i++) {
      _positions[visible[i].id] = (page, i);
    }
    page.raw = raw;
    page.visible = visible;
    final chunk = (after: page.after, rows: visible, incoming: incoming);
    _root = _root?.put(chunk, ascending) ?? _Messages(chunk, null, null);
    _setExpiry(page, earliest);
    return true;
  }

  void _setExpiry(_Window page, DateTime? earliest) {
    final old = page.expiry;
    if (old == earliest) return;
    if (old != null) {
      final pages = _expiries[old]!;
      pages.remove(page);
      if (pages.isEmpty) _expiries.remove(old);
    }
    page.expiry = earliest;
    if (earliest != null) (_expiries[earliest] ??= {}).add(page);
  }

  void _publish() {
    final earliest = _expiries.firstKey();
    if (earliest != _nextExpiry) {
      _expiry?.cancel();
      _nextExpiry = earliest;
      if (earliest != null) {
        _expiry = Timer(earliest.difference(DateTime.now()), () {
          _nextExpiry = null;
          for (final page in _expiries[earliest]!.toList(growable: false)) {
            _replace(page, page.raw, expired: true);
          }
          _publish();
        });
      }
    }
    messages = _root ?? const [];
    _syncQuotes();
    if (messages.isNotEmpty) {
      _confirmedEmpty = false;
    } else if (_live && !fromCache && !loading && !hasMore && _bridges.isEmpty && failure == null) {
      _confirmedEmpty = true;
    }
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
