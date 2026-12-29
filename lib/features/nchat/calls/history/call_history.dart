import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

import 'call_record.dart';
import 'history_cache.dart';

final class _Lane {
  _Lane(this.lane, String owner, NovaStore store)
    : query =
          (switch (lane) {
                CallLane.room =>
                  store.collection('users').doc(owner).collection('roomCalls'),
                CallLane.incoming =>
                  store.collection('calls').where('calleeId', isEqualTo: owner),
                CallLane.outgoing =>
                  store.collection('calls').where('callerId', isEqualTo: owner),
              })
              .orderBy('createdAt', descending: true)
              .orderBy(NovaField.documentId, descending: true);

  final CallLane lane;
  final NovaQuery query;
  final window = CallWindow();
  StreamSubscription<NovaPage>? subscription;
  NovaRow? cursor;
  Timer? timeout;
  bool received = false;
  bool stale = false;
  bool pageFailed = false;

  void stop() {
    timeout?.cancel();
    unawaited(subscription?.cancel());
    subscription = null;
  }
}

final class CallHistory extends ChangeNotifier {
  CallHistory(this.owner) : _cache = HistoryCache(owner), _lanes = [] {
    if (!valid) return;
    for (final lane in CallLane.values) {
      _lanes.add(_Lane(lane, owner, NovaStore.instance));
    }
    _settings.addListener(_preferences);
    unawaited(_loadRemoved());
    _preferences();
    for (final lane in _lanes) {
      unawaited(_restore(lane));
      _watch(lane);
    }
  }

  static const _limit = 24;
  final String owner;
  final HistoryCache _cache;
  final List<_Lane> _lanes;
  final _settings = NChatSettings.instance;
  final _chat = ChatService.instance;
  final _profiles = <String, Map<String, String>>{};
  final _pending = <String>{};
  bool _closed = false;
  bool _paging = false;
  Set<String>? _removed;
  bool _removalFailed = false;
  Timer? _resolve;
  List<CallRecord> _records = const [];
  MissedReads _reads = MissedReads(0, const []);
  Set<String> _favorites = const {};

  bool get valid => !_closed && _chat.uid == owner;
  bool get loading =>
      _removed == null && !_removalFailed ||
      _records.isEmpty && _lanes.any((l) => !l.received && !l.stale);
  bool get stale => _removalFailed || _lanes.any((l) => l.stale);
  bool get pageFailed => _lanes.any((l) => l.pageFailed);
  bool get canLoadMore => _lanes.any((l) => l.cursor != null);
  bool get paging => _paging;
  bool get saving => _settings.owner != owner;
  List<CallRecord> get records => _records;
  bool unread(CallRecord row) => _reads.unread(row);
  int get unreadCount => _records.where(unread).length;
  bool favorite(String id) => _favorites.contains(id);
  bool get decorations =>
      !_settings.flag('disableDecorations') && !_settings.flag('dataSaver');
  bool get saveData =>
      _settings.flag('dataSaver') || _settings.flag('lowBandwidth');

  String nickname(String conversationId) =>
      _settings.owner != owner || conversationId.isEmpty
      ? ''
      : _settings.text('nickname', room: conversationId).trim();

  String name(CallRecord row, String unknown) {
    final alias = nickname(row.conversationId);
    if (alias.isNotEmpty) return alias;
    final display = _profiles[row.peer]?['nickname']?.trim() ?? '';
    if (display.isNotEmpty) return display;
    return row.title.isNotEmpty ? row.title : unknown;
  }

  Map<String, String> card(CallRecord row) =>
      _profiles[row.peer] ??
      {'uid': row.peer, if (row.title.isNotEmpty) 'nickname': row.title};

  Iterable<CallRecord> filter(HistoryFilter filter, String text) {
    final query = text.trim().toLowerCase();
    return _records.where((row) {
      if (!row.matches(filter)) return false;
      if (query.isEmpty) return true;
      final card = _profiles[row.peer];
      final username = card?['username'] ?? '';
      return nickname(row.conversationId).toLowerCase().contains(query) ||
          row.title.toLowerCase().contains(query) ||
          (card?['nickname']?.toLowerCase().contains(query) ?? false) ||
          (username.isNotEmpty && '@$username'.toLowerCase().contains(query));
    });
  }

  void _preferences() {
    if (!valid) return;
    _reads = _settings.owner == owner
        ? MissedReads(
            _settings.number('callHistoryReadThrough'),
            _settings.list('readMissedCalls'),
          )
        : MissedReads(0, const []);
    _favorites = _settings.owner == owner
        ? _settings.list('favorites').toSet()
        : const {};
    notifyListeners();
  }

  Future<bool> markRead([CallRecord? row]) async {
    if (!valid || saving || (row != null && !unread(row))) return false;
    return _settings.update(
      row == null ? _reads.markAll(_records) : _reads.mark(row),
    );
  }

  Future<void> _loadRemoved() async {
    _removalFailed = false;
    try {
      _removed = await _cache.removed();
    } on Exception catch (error) {
      _removalFailed = true;
      Logs.messages.log('Hidden call history: ${error.runtimeType}');
    }
    if (valid) _publish();
  }

  Future<bool> remove(Set<String> keys) async {
    if (!valid || _removed == null) return false;
    try {
      _removed = await _cache.remove(
        _records.where((row) => keys.contains(row.key)),
      );
      if (!valid) return false;
      _publish();
      return _removed!.containsAll(keys);
    } on Exception catch (error) {
      Logs.messages.log('Call history removal: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> _restore(_Lane lane) async {
    final local = await _cache.load(lane.lane);
    if (!valid || lane.received || local.isEmpty) return;
    lane.window.head = local;
    _publish();
  }

  List<CallRecord> _parse(_Lane lane, NovaPage page) => [
    for (final doc in page.docs)
      if (CallRecord.parse(owner, lane.lane, doc.id, doc.data())
          case final row?)
        row,
  ];

  void _watch(_Lane lane) {
    lane.stop();
    lane.stale = false;
    lane.timeout = Timer(const Duration(seconds: 10), () {
      if (!valid) return;
      lane.stale = true;
      notifyListeners();
    });
    lane.subscription = lane.query
        .limit(_limit)
        .snapshots()
        .listen(
          (page) {
            if (!valid) return;
            lane.timeout?.cancel();
            lane.stale = page.fromCache;
            if (page.fromCache) {
              notifyListeners();
              return;
            }
            final rows = _parse(lane, page);
            final full = page.size == _limit;
            final continuous = lane.window.replaceHead(
              rows,
              full: full && lane.received,
            );
            if (!lane.received || !continuous) {
              lane.cursor = full ? page.docs.last : null;
              lane.pageFailed = false;
            }
            lane.received = true;
            unawaited(_cache.store(lane.lane, rows, _profiles));
            _publish();
          },
          onError: (Object error) {
            if (!valid) return;
            lane.timeout?.cancel();
            lane.stale = true;
            if (error is FirebaseException &&
                (error.code == 'permission-denied' ||
                    error.code == 'unauthenticated')) {
              lane.received = true;
              lane.cursor = null;
              lane.window.replaceHead(const [], full: false);
              unawaited(_cache.store(lane.lane, const [], const {}));
            }
            Logs.messages.log('Call history sync failed: ${error.runtimeType}');
            _publish();
          },
        );
  }

  void retry() {
    if (!valid) return;
    if (_removalFailed) unawaited(_loadRemoved());
    for (final lane in _lanes.where((item) => item.stale)) {
      _watch(lane);
    }
    _publish();
  }

  Future<void> loadMore() async {
    if (!valid || _paging || !canLoadMore) return;
    _paging = true;
    notifyListeners();
    final retrying = pageFailed;
    await Future.wait(
      _lanes
          .where(
            (lane) => lane.cursor != null && (!retrying || lane.pageFailed),
          )
          .map(_next),
    );
    if (!valid) return;
    _paging = false;
    _publish();
  }

  Future<void> _next(_Lane lane) async {
    final cursor = lane.cursor!;
    lane.pageFailed = false;
    try {
      final page = await lane.query
          .startAfterDocument(cursor)
          .limit(_limit)
          .get();
      if (!valid || lane.cursor != cursor) return;
      lane.window.append(_parse(lane, page));
      lane.cursor = page.size == _limit ? page.docs.last : null;
    } on FirebaseException catch (error) {
      if (!valid || lane.cursor != cursor) return;
      lane.pageFailed = true;
      Logs.messages.log('Call history page failed: ${error.code}');
    }
  }

  void _publish() {
    final hidden = _removed;
    if (hidden == null) {
      notifyListeners();
      return;
    }
    final rows = CallWindow.merge(_lanes.map((lane) => lane.window));
    _records = hidden.isEmpty
        ? rows
        : rows
              .where((row) => !hidden.contains(row.key))
              .toList(growable: false);
    notifyListeners();
    _resolve ??= Timer(const Duration(milliseconds: 60), _resolvePeers);
  }

  Future<void> _resolvePeers() async {
    _resolve = null;
    if (!valid) return;
    final missing = [
      for (final row in _records)
        if (row.peer.isNotEmpty &&
            !_profiles.containsKey(row.peer) &&
            _pending.add(row.peer))
          row.peer,
    ];
    if (missing.isEmpty) return;
    final cards = await _chat.peerCards(missing);
    _pending.removeAll(missing);
    if (!valid || cards.isEmpty) return;
    _profiles.addAll(cards);
    for (final lane in _lanes) {
      if (lane.received &&
          lane.window.head.any((row) => cards.containsKey(row.peer))) {
        unawaited(_cache.store(lane.lane, lane.window.head, _profiles));
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _settings.removeListener(_preferences);
    _resolve?.cancel();
    for (final lane in _lanes) {
      lane.stop();
    }
    super.dispose();
  }
}
