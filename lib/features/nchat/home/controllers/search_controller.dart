import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/nova_store.dart' show FirebaseException;
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';

import '../models/search.dart';

class SearchResults {
  final chats = <String, Conversation>{};
  final directory = <String, Conversation>{};
  final people = <String, Map<String, String>>{};
  final clans = <String, Clan>{};
  final hits = <String, HomeHit>{};
  final localHits = <String>{};
  final cursors = <String, dynamic>{};
  int offset = 0;
  bool busy = false;
  bool failed = false;
  bool initialized = false;
  bool get more => cursors.isNotEmpty;
  bool get empty =>
      chats.isEmpty &&
      people.isEmpty &&
      directory.isEmpty &&
      clans.isEmpty &&
      hits.isEmpty;
}

class HomeSearchController extends ChangeNotifier {
  HomeSearchController({
    required this.uid,
    this.saved = false,
    Iterable<Conversation> initial = const [],
    this.archived = false,
    Map<String, Map<String, String>> initialPeers = const {},
  }) {
    peers.addAll(initialPeers);
    _recent = uid.isEmpty
        ? const []
        : (_box.get(_history) as List?)?.whereType<String>().toList() ??
              const [];
    hasSnapshot = initial.isNotEmpty;
    _setRooms(initial);
    if (uid.isNotEmpty) unawaited(_prepare());
  }

  final String uid;
  final bool saved;
  final bool archived;
  final _chat = ChatService.instance;
  final _index = HomeSearchIndex();
  final _settings = NChatSettings.instance;
  final _results = <HomeSearchTab, SearchResults>{};
  final peers = <String, Map<String, String>>{};
  final _rooms = <String, Conversation>{};
  List<String> _ids = const [];
  StreamSubscription<List<Conversation>>? _subscription;
  late List<String> _recent;
  List<String> get recent => _recent;
  String get _history => 'nchatSearch:$uid';
  Box get _box => Hive.box(HiveBox.kumaanime.boxName);
  List<Map<String, String>> suggestions = const [];
  HomeSearchTab tab = HomeSearchTab.all;
  String query = '';
  DateTime? day;
  Timer? _debounce;
  Timer? _expiry;
  List<String> _savedRefs = const [];
  Completer<void>? _abort;
  bool _disposed = false;
  bool loading = true;
  bool offline = false;
  bool get current =>
      !_disposed &&
      uid.isNotEmpty &&
      uid == _chat.uid &&
      (_settings.owner == uid || !_settings.loaded);
  bool get invite => !saved && isChatInviteQuery(query);
  bool get browsing =>
      !saved &&
      query.isEmpty &&
      day == null &&
      (!tab.messagesOnly || tab == HomeSearchTab.messages);
  SearchResults get results => _results.putIfAbsent(tab, SearchResults.new);

  bool _allowed(Conversation c) =>
      c.kind != 'support' &&
      !c.id.startsWith('support_') &&
      c.participants.contains(uid) &&
      !c.isHiddenFor(uid) &&
      (!archived || _chat.archived.contains(c.id)) &&
      (c.kind != 'direct' || !_chat.blocked.contains(c.otherParticipant(uid)));

  void _setRooms(Iterable<Conversation> rows) {
    final removed = _rooms.keys.toSet();
    for (final room in rows.where(_allowed)) {
      removed.remove(room.id);
      _rooms[room.id] = room;
      _indexRoom(room);
    }
    for (final id in removed) {
      _dropRoom(id);
    }
    _ids = _rooms.keys.toList(growable: false);
  }

  void _indexRoom(Conversation c) => _index.addRoom(
    c,
    uid,
    c.kind == 'direct' ? peers[c.otherParticipant(uid)] : null,
    _settings.text('nickname', room: c.id),
  );

  Future<void> _prepare() async {
    try {
      await _chat.loadPrefs();
      if (!current) return;
      if (_rooms.isEmpty) {
        final cached = await _chat.cachedConversations();
        if (!current) return;
        _setRooms(cached);
      }
      if (!saved) {
        var indexed = 0;
        for (final room in _rooms.values.toList(growable: false)) {
          if (!_box.containsKey('chat_cache_${room.id}:$uid')) continue;
          final items = await _chat.cachedMessages(room.id);
          if (!current) return;
          _index.addMessages(room, uid, items);
          if (++indexed % 24 == 0) {
            _local();
            notifyListeners();
            await Future<void>.delayed(Duration.zero);
            if (!current) return;
          }
        }
        _local();
        notifyListeners();
      }
      if (_rooms.isEmpty || saved || !hasSnapshot) {
        final live = await _chat.fetchConversations();
        if (!current) return;
        _setRooms(live);
      }
      _subscription ??= _chat.watchConversations().listen(
        _reconcile,
        onError: (Object error) {
          if (!current) return;
          if (error is FirebaseException &&
              const {
                'permission-denied',
                'unauthenticated',
              }.contains(error.code)) {
            _reconcile(const []);
          }
          offline = true;
          notifyListeners();
        },
        onDone: () => _subscription = null,
      );
      if (!saved) unawaited(_suggest());
      offline = false;
    } on Exception catch (error) {
      Logs.messages.log('Search scope unavailable: ${error.runtimeType}');
      offline = true;
    } finally {
      if (current) {
        loading = false;
        _restart(immediate: true);
      }
    }
  }

  late final bool hasSnapshot;

  void _reconcile(List<Conversation> rooms) {
    if (!current) return;
    final allowed = {
      for (final room in rooms)
        if (_allowed(room)) room.id: room,
    };
    final revoked = _rooms.keys
        .where((id) => !allowed.containsKey(id))
        .toList(growable: false);
    for (final id in revoked) {
      _dropRoom(id);
    }
    var changed = revoked.isNotEmpty || offline;
    offline = false;
    var addedRooms = false;
    for (final room in allowed.values) {
      final previous = _rooms[room.id];
      if (identical(room, previous)) continue;
      addedRooms |= previous == null;
      if (previous != null && previous.clearedAt[uid] != room.clearedAt[uid]) {
        _index.removeRoom(room.id);
      }
      _rooms[room.id] = room;
      _indexRoom(room);
      for (final state in _results.values) {
        if (state.chats.containsKey(room.id)) state.chats[room.id] = room;
        state.hits.removeWhere(
          (_, hit) =>
              hit.room.id == room.id &&
              !HomeSearchIndex.visible(room, hit.message, uid),
        );
      }
      changed = true;
    }
    if (!changed) return;
    // Cursors refer to indices in a fixed room list. Keep offsets valid for
    // existing pages; removed rooms cannot contribute local or remote hits.
    if (addedRooms) {
      final seen = _ids.toSet();
      _ids = [..._ids, ...allowed.keys.where(seen.add)];
    }
    _local();
    notifyListeners();
  }

  void _dropRoom(String id) {
    final removed = _rooms.remove(id);
    _index.removeRoom(id);
    if (removed?.kind == 'direct') {
      final peer = removed!.otherParticipant(uid);
      suggestions = suggestions.where((item) => item['uid'] != peer).toList();
      peers.remove(peer);
      for (final state in _results.values) {
        state.people.remove(peer);
      }
    }
    for (final state in _results.values) {
      state.chats.remove(id);
      state.hits.removeWhere((_, hit) => hit.room.id == id);
      state.localHits.removeWhere((key) => key.startsWith('$id/'));
    }
  }

  Future<void> refreshRoom(String id) async {
    if (!current || !_rooms.containsKey(id)) return;
    final previous = _rooms[id];
    try {
      final fresh = await _chat.getConversation(id, throwOnError: true);
      if (!current || !identical(_rooms[id], previous)) return;
      if (fresh == null || !_allowed(fresh)) {
        _dropRoom(id);
      } else {
        final ids = {
          for (final state in _results.values)
            for (final hit in state.hits.values)
              if (hit.room.id == id) hit.message.id,
        };
        final verified = await _chat.fetchMessageHits(id, ids);
        if (!current || !identical(_rooms[id], previous)) return;
        _rooms[id] = fresh;
        _index.removeRoom(id);
        _indexRoom(fresh);
        for (final state in _results.values) {
          if (state.chats.containsKey(id)) state.chats[id] = fresh;
          state.hits.removeWhere(
            (_, hit) =>
                hit.room.id == id && !verified.containsKey(hit.message.id),
          );
          for (final row in verified.values) {
            final key = '$id/${row.id}';
            if (!state.hits.containsKey(key)) continue;
            if (HomeSearchIndex.visible(fresh, row, uid) &&
                HomeSearchIndex.contains(row, query.toLowerCase())) {
              state.hits[key] = (room: fresh, message: row);
            } else {
              state.hits.remove(key);
            }
          }
        }
        if (!saved) {
          final cached = await _chat.cachedMessages(id);
          if (!current || !identical(_rooms[id], fresh)) return;
          _index.addMessages(
            fresh,
            uid,
            cached.where((row) => !ids.contains(row.id)),
          );
          _index.addMessages(fresh, uid, verified.values);
        }
      }
    } on FirebaseException catch (error) {
      if (!current || !identical(_rooms[id], previous)) return;
      if (const {'permission-denied', 'unauthenticated'}.contains(error.code)) {
        _dropRoom(id);
      } else {
        offline = true;
      }
    }
    _scheduleExpiry();
    notifyListeners();
  }

  void refreshSaved() {
    if (!saved || !current || loading || _settings.owner != uid) return;
    final next = _settings.list('savedMessages');
    if (!listEquals(_savedRefs, next)) _restart(immediate: true);
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final now = DateTime.now();
    DateTime? next;
    void schedule(DateTime? time) {
      if (time != null &&
          time.isAfter(now) &&
          (next == null || time.isBefore(next!)))
        next = time;
    }

    for (final c in results.chats.values) {
      schedule(c.lastMessageExpiresAt);
    }
    for (final hit in results.hits.values) {
      schedule(hit.message.expiresAt);
    }
    if (next == null) return;
    _expiry = Timer(next!.difference(now), () {
      if (!current) return;
      for (final state in _results.values) {
        state.hits.removeWhere((_, value) => value.message.isExpired);
      }
      notifyListeners();
      _scheduleExpiry();
    });
  }

  Future<void> _suggest() async {
    if (archived) return;
    final ids = _rooms.values
        .where((c) => c.kind == 'direct')
        .map((c) => c.otherParticipant(uid))
        .where(_showUser)
        .take(20)
        .toList();
    final missing = ids.where((id) => !peers.containsKey(id)).toList();
    if (missing.isNotEmpty) {
      final cards = await _chat.peerCards(missing);
      if (!current) return;
      final active = {
        for (final room in _rooms.values)
          if (room.kind == 'direct') room.otherParticipant(uid),
      };
      ids.removeWhere((id) => !active.contains(id) || !_showUser(id));
      for (final id in ids) {
        if (cards[id] case final card?) peers[id] = card;
      }
    }
    suggestions = [
      for (final id in ids)
        if (peers[id] case final card?) card,
    ];
    for (final room in _rooms.values) {
      if (room.kind == 'direct' &&
          peers.containsKey(room.otherParticipant(uid)))
        _indexRoom(room);
    }
    _local();
    notifyListeners();
  }

  bool _showUser(String? id) =>
      id != null &&
      id.isNotEmpty &&
      id != uid &&
      !_chat.blocked.contains(id) &&
      !_chat.ignored.contains(id);

  Future<void> history({bool clear = false}) async {
    if (!current ||
        !clear &&
            (query.isEmpty ||
                invite ||
                saved ||
                query.length > 320 ||
                query.runes.length > 160))
      return;
    final next = clear
        ? <String>[]
        : [
            query,
            ..._recent
                .where((q) => q.toLowerCase() != query.toLowerCase())
                .take(9),
          ];
    try {
      await _box.put(_history, next);
    } on HiveError catch (error) {
      Logs.messages.log('Search history unavailable: ${error.runtimeType}');
      return;
    }
    if (!current) return;
    _recent = next;
    notifyListeners();
  }

  void change(String raw) {
    if (query == raw.trim()) return;
    query = raw.trim();
    _restart();
  }

  void selectDate(DateTime? date) {
    day = date;
    if (date != null && !tab.messagesOnly) tab = HomeSearchTab.messages;
    _restart(immediate: true);
  }

  void _cancel() {
    _debounce?.cancel();
    _abort?.complete();
    _abort = null;
  }

  void _restart({bool immediate = false}) {
    _cancel();
    _results.clear();
    if (saved) _savedRefs = _settings.list('savedMessages').toList();
    _local();
    notifyListeners();
    if (!loading && !browsing && !invite) {
      _debounce = Timer(
        immediate ? Duration.zero : const Duration(milliseconds: 270),
        load,
      );
    }
  }

  void select(HomeSearchTab value) {
    if (tab == value) return;
    _cancel();
    if (results.busy) _results.remove(tab);
    tab = value;
    if (!tab.messagesOnly && day != null) {
      day = null;
      _restart(immediate: true);
      return;
    }
    _local();
    results.hits.removeWhere((_, hit) => hit.message.isExpired);
    _scheduleExpiry();
    notifyListeners();
    if (!results.initialized) load();
  }

  String get _folded => nchatSearchQuery(query).toLowerCase();

  void _local() {
    if (browsing ||
        invite ||
        saved ||
        query.length > 320 ||
        query.runes.length > 160)
      return;
    final state = results;
    final term = _folded;
    final bodyTerm = query.toLowerCase();
    if (!tab.messagesOnly && tab != HomeSearchTab.people && term.isNotEmpty) {
      for (final room in _rooms.values) {
        if (tab.includes(room) && _index.matches(room.id, term))
          state.chats[room.id] = room;
      }
    }
    if (!state.initialized && (tab.messagesOnly || tab == HomeSearchTab.all)) {
      for (final hit in _index.search(tab, bodyTerm, day)) {
        final room = _rooms[hit.room.id];
        if (room != null && HomeSearchIndex.visible(room, hit.message, uid))
          state.hits['${room.id}/${hit.message.id}'] = (
            room: room,
            message: hit.message,
          );
      }
    }
    _scheduleExpiry();
  }

  Future<void> retry() async {
    if (offline && !loading) {
      loading = true;
      notifyListeners();
      await _prepare();
    } else {
      await load();
    }
  }

  Future<void> load() async {
    if (!current || loading || browsing || invite || results.busy) return;
    if (query.length > 320 || query.runes.length > 160) {
      results.initialized = true;
      notifyListeners();
      return;
    }
    _debounce?.cancel();
    final state = results;
    if (!state.initialized) {
      state.initialized = true;
      if (saved) {
        state.cursors['saved'] = null;
      } else {
        if ((tab.messagesOnly || tab == HomeSearchTab.all) && _ids.isNotEmpty)
          state.cursors['messages'] = null;
        if (!archived && _folded.isNotEmpty) {
          if (tab == HomeSearchTab.all ||
              tab == HomeSearchTab.people ||
              tab == HomeSearchTab.chats)
            state.cursors['people'] = null;
          if (tab == HomeSearchTab.all ||
              tab == HomeSearchTab.chats ||
              tab == HomeSearchTab.groups ||
              tab == HomeSearchTab.communities)
            state.cursors['directory'] = null;
          if (tab == HomeSearchTab.all || tab == HomeSearchTab.clans)
            state.cursors['clans'] = null;
        }
      }
    }
    state.busy = true;
    state.failed = false;
    final run = _abort = Completer<void>();
    notifyListeners();
    try {
      await Future.wait([
        for (final source in state.cursors.keys.toList())
          _scan(source, state, run),
      ]);
      if (!current || run.isCompleted) return;
      final missing = <String>{};
      for (final c in state.chats.values.followedBy(
        state.hits.values.map((h) => h.room),
      )) {
        final id = c.otherParticipant(uid);
        if (c.kind == 'direct' && !peers.containsKey(id)) missing.add(id);
      }
      if (missing.isNotEmpty) {
        final ids = missing.toList(growable: false);
        for (var start = 0; start < ids.length; start += 30) {
          final cards = await _chat.peerCards(
            ids.getRange(start, (start + 30).clamp(0, ids.length)),
          );
          if (!current || run.isCompleted) return;
          for (final entry in cards.entries) {
            if (_showUser(entry.key)) peers[entry.key] = entry.value;
          }
          if (cards.isNotEmpty) notifyListeners();
        }
      }
    } on Exception catch (error) {
      if (current && !run.isCompleted) {
        Logs.messages.log('Search unavailable: ${error.runtimeType}');
        state.failed = true;
      }
    } finally {
      if (current && !run.isCompleted) {
        state.busy = false;
        _abort = null;
        _scheduleExpiry();
        notifyListeners();
      }
    }
  }

  Future<void> _scan(
    String source,
    SearchResults state,
    Completer<void> run,
  ) async {
    final before = state.hits.length;
    final limit = _settings.flag('lowBandwidth') || _settings.flag('dataSaver')
        ? 1
        : switch (NChatPerformance.tier.value) {
            NChatTier.lite => 1,
            NChatTier.balanced => 2,
            NChatTier.high => 4,
          };
    for (var i = 0; i < limit && current && !run.isCompleted; i++) {
      await _page(source, state, run);
      if ((source != 'messages' && source != 'saved') ||
          !state.cursors.containsKey(source) ||
          state.hits.length > before)
        break;
    }
  }

  Future<void> _page(
    String source,
    SearchResults state,
    Completer<void> run,
  ) async {
    final start = state.offset;
    final cursor = state.cursors[source];
    if (source == 'clans') {
      final found = await ClanService.instance.browsePublic(
        query: query,
        after: cursor as Clan?,
      );
      if (!current || run.isCompleted) return;
      for (final clan in found) {
        state.clans[clan.id] = clan;
      }
      if (found.length == 30) {
        state.cursors[source] = found.last;
      } else {
        state.cursors.remove(source);
      }
      return;
    }
    final refs = saved ? _savedRefs : _ids;
    final end = (start + (saved ? 24 : 32)).clamp(0, refs.length);
    final date = day;
    final response = await novaMemberCall(
      'nchatSearch',
      const Duration(seconds: 20),
      {
        'owner': uid,
        'action': source,
        'query': source == 'people' || source == 'directory'
            ? nchatSearchQuery(query)
            : query,
        if (cursor != null) 'cursor': cursor,
        if (source == 'messages') ...{
          'rooms': refs.sublist(start, end),
          'kind': tab.messagesOnly ? tab.name : 'messages',
        },
        if (source == 'saved') ...{
          'refs': refs.sublist(start, end),
          if (tab.messagesOnly) 'kind': tab.name,
        },
        if (source == 'directory' && tab == HomeSearchTab.groups)
          'kind': 'group',
        if (source == 'directory' && tab == HomeSearchTab.communities)
          'kind': 'community',
        if (date != null) ...{
          'from': DateTime(
            date.year,
            date.month,
            date.day,
          ).millisecondsSinceEpoch,
          'until': DateTime(
            date.year,
            date.month,
            date.day + 1,
          ).millisecondsSinceEpoch,
        },
      },
      abortTrigger: run.future,
    );
    if (!current || run.isCompleted) return;
    final next = response['next'];
    if (source == 'people') {
      final ids = (response['rows'] as List).whereType<String>().where(
        _showUser,
      );
      final cards = await _chat.peerCards(ids);
      if (!current || run.isCompleted) return;
      for (final entry in cards.entries) {
        if (!_showUser(entry.key)) continue;
        peers[entry.key] = entry.value;
        if (tab != HomeSearchTab.chats) state.people[entry.key] = entry.value;
      }
      for (final c in _rooms.values) {
        if (tab == HomeSearchTab.people ||
            c.kind != 'direct' ||
            !cards.containsKey(c.otherParticipant(uid)))
          continue;
        _indexRoom(c);
        state.chats[c.id] = c;
      }
    } else if (source == 'directory') {
      for (final item
          in (response['rows'] as List).cast<Map<String, dynamic>>()) {
        final c = Conversation.fromMap(item, item['id'] as String);
        if (!_rooms.containsKey(c.id) && tab.includes(c))
          state.directory[c.id] = c;
      }
    } else {
      if (source == 'messages') {
        if (start == 0 && cursor == null)
          state.localHits.addAll(state.hits.keys);
        final stop = next is Map ? start + (next['room'] as int) : end;
        if (stop > start && state.localHits.isNotEmpty) {
          final checked = refs.getRange(start, stop).toSet();
          state.hits.removeWhere(
            (key, hit) =>
                checked.contains(hit.room.id) && state.localHits.remove(key),
          );
        }
      }
      for (final item
          in (response['hits'] as List).cast<Map<String, dynamic>>()) {
        final c = _rooms[item['room']];
        if (c == null) continue;
        final msg = ChatMessage.fromMap(item, item['id'] as String);
        final key = '${c.id}/${msg.id}';
        state.localHits.remove(key);
        if (HomeSearchIndex.visible(c, msg, uid))
          state.hits[key] = (room: c, message: msg);
      }
      if (next == null) {
        state.offset = end;
        if (end < refs.length) {
          state.cursors[source] = null;
          return;
        }
      }
    }
    if (next != null) {
      state.cursors[source] = next;
    } else {
      state.cursors.remove(source);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_subscription?.cancel());
    _expiry?.cancel();
    _cancel();
    super.dispose();
  }
}
