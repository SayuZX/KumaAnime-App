import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/features/nchat/home/controllers/inbox_presence.dart';
import 'package:kumaanime/features/nchat/home/models/folders.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/repositories/board_reads.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatInbox.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

typedef InboxPeer = Map<String, String>;
typedef InboxRoom = ({Conversation conversation, InboxPeer peer, bool profile});
typedef InboxResults = ({
  List<Conversation> rows,
  List<InboxPeer> users,
  int unread,
  int archivedUnread,
  int pinned,
  Map<String, int> counts,
  Map<InboxSpace, InboxIndicator> indicators,
  Set<String> joined,
});

/// Owns the account-scoped list, user lookup and split-pane selection. The room
/// has a separate listenable, so typing a search never rebuilds its composer.
class InboxController extends ChangeNotifier {
  InboxController(this.uid, {bool archived = false})
    : _archived = archived,
      _archiveOnly = archived {
    scroll.addListener(_nearEnd);
    _settings.addListener(_settingsChanged);
    _drafts = _chat.draftChanges.listen((id) {
      if (current && _visible && results().rows.any((room) => room.id == id)) {
        feed.value++;
      }
    });
  }

  final bool _archiveOnly;

  final String uid;
  final _chat = ChatService.instance;
  final _settings = NChatSettings.instance;
  static const _pageSize = 48;
  int _window = _pageSize;
  bool hasMore = false;
  Object get appearance => (
    _settings.flag('disableDecorations'),
    _settings.flag('dataSaver'),
    _settings.flag('autoDraft'),
    _settings.text('swipeRight'),
    _settings.text('swipeRightFull'),
    _settings.text('swipeLeft'),
    _settings.text('swipeLeftFull'),
    _settings.flag('haptics'),
  );
  int _liveRevision = 0;
  Timer? _reconnect;
  Timer? _expiry;
  int _failureCount = 0;
  Map<String, FolderRule> rules = const {};
  Set<String> hidden = const {};
  bool get showUnread => _settings.flag('showUnread');
  bool previewOf(String id) =>
      showPreview &&
      _settings.flag('chatPreview', room: id) &&
      !_settings.flag('hidePreview', room: id);
  String senderName(Conversation c) =>
      _peerCache[c.lastSenderId]?['nickname'] ?? c.lastSenderId;
  final search = TextEditingController();
  final searchFocus = FocusNode();
  final scroll = ScrollController();
  final _offsets = <Object, ({double pixels, int window})>{};
  Object get _category => (space, filter, _folderId, archived);
  void _rememberPosition() {
    if (query.isEmpty && scroll.hasClients)
      _offsets[_category] = (pixels: scroll.offset, window: _window);
  }

  final room = ValueNotifier<InboxRoom?>(null);
  final feed = ValueNotifier<int>(0);
  InboxResults? _resultsCache;
  InboxSpace space = InboxSpace.chats;
  NChatInboxFilter _chatFilter = NChatInboxFilter.all;
  String? _chatFolder;
  bool get inChats => space == InboxSpace.chats || archived;
  bool get inviteQuery => isChatInviteQuery(query);
  final _peerCache = <String, InboxPeer>{};
  Map<String, InboxPeer> get searchPeers => _peerCache;
  final _pendingPeers = <String>{};
  late final presence = InboxPresence(_chat.watchMemberCards, _updatePeers);
  bool _resolveScheduled = false;
  late final StreamSubscription<String> _drafts;
  StreamSubscription<List<Conversation>>? _sub;
  Timer? _timeout;
  Timer? _debounce;
  Completer<void>? _searchAbort;
  int _subscriptionId = 0;
  int _searchId = 0;
  bool _disposed = false;
  bool _visible = false;
  bool _archived;
  bool loaded = false;
  bool failed = false;
  bool searching = false;
  bool searchFailed = false;
  List<Conversation> conversations = const [];
  List<InboxPeer> _results = const [];
  NChatInboxFilter filter = NChatInboxFilter.all;
  String query = '';
  String _foldedQuery = '';
  String? _folderId;
  List<NChatFolder> folders = const [];
  late final _favorites = InboxFavorites(
    Hive.box(HiveBox.kumaanime.boxName),
    uid,
    settings: _settings,
  );
  bool get current => !_disposed && uid == _chat.uid;
  bool get visible => _visible;
  bool get archived => _archived;
  String? get folderId => _folderId;
  bool get contacts => filter == NChatInboxFilter.contacts;
  bool get all =>
      inChats &&
      !archived &&
      filter == NChatInboxFilter.all &&
      _folderId == null;
  bool get showPreview {
    final account = NChatAccountService.instance;
    return account.isLoadedFor(uid) &&
        _settings.owner == uid &&
        _settings.flag('messagePreview');
  }

  bool favorite(String id) => _favorites.ids.contains(id);

  Future<void> setFavorite(String id, bool value) async {
    if (!current) return;
    await _favorites.set(id, value);
    if (current) notifyListeners();
  }

  void refreshFolders() {
    _resultsCache = null;
    final types = _settings.list('folderTypes');
    hidden = _settings.list('hiddenCategories').toSet();
    final all = _chat.folders;
    rules = {for (final folder in all) folder.id: FolderRule(folder, types)};
    folders = all.where((f) => !hidden.contains(f.id)).toList();
    if (!folders.any((item) => item.id == _folderId)) _folderId = null;
    if (hidden.contains('filter:${filter.name}')) filter = NChatInboxFilter.all;
    if (hidden.contains('space:${space.name}')) space = InboxSpace.chats;
  }

  void _settingsChanged() {
    if (!current || _settings.owner != uid) {
      if (!_disposed && _settings.owner != uid) {
        _searchId++;
        conversations = const [];
        _results = const [];
        _peerCache.clear();
        presence.suspend();
        room.value = null;
        _stopListening();
        _cancelSearch();
        notifyListeners();
      }
      return;
    }
    if (_visible) presence.resume();
    _favorites.reload();
    refreshFolders();
    final active = room.value?.conversation;
    if (active != null) _updateRoom(active);
    if (_visible) notifyListeners();
  }

  void _nearEnd() {
    if (scroll.hasClients && scroll.position.extentAfter < 440 && hasMore)
      loadMore();
  }

  void loadMore() {
    if (!hasMore || !current || !_visible) return;
    _window += _pageSize;
    _publishRows();
    _resolvePeers();
  }

  Future<void> refresh() async {
    final version = _liveRevision;
    final subscription = _subscriptionId;
    try {
      final fresh = await _chat.fetchConversations();
      if (!current ||
          subscription != _subscriptionId ||
          version != _liveRevision)
        return;
      final reconnect = failed;
      _accept(fresh, live: true);
      if (reconnect) retry();
    } catch (error) {
      if (current && subscription == _subscriptionId) {
        failed = true;
        notifyListeners();
      }
    }
  }

  @override
  void notifyListeners() {
    _resultsCache = _collect();
    super.notifyListeners();
  }

  void _publishRows() {
    _resultsCache = _collect();
    feed.value++;
  }

  void resume(bool visible) {
    if (_visible == visible) return;
    _visible = visible;
    if (!visible) {
      presence.suspend();
      _stopListening();
      _cancelSearch();
      _searchId++;
      notifyListeners();
      return;
    }
    if (!current) return;
    presence.resume();
    _favorites.reload();
    unawaited(_favorites.migrate());
    refreshFolders();
    retry();
    if (searching) {
      scheduleSearch();
    } else {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(_settingsChanged);
    presence.dispose();
    unawaited(_drafts.cancel());
    _stopListening();
    _cancelSearch();
    search.dispose();
    searchFocus.dispose();
    scroll.dispose();
    room.dispose();
    feed.dispose();
    super.dispose();
  }

  void _stopListening() {
    _subscriptionId++;
    _reconnect?.cancel();
    _expiry?.cancel();
    _timeout?.cancel();
    _sub?.cancel();
    _sub = null;
    _pendingPeers.clear();
  }

  void retry() {
    if (!current || !_visible) return;
    _stopListening();
    _scheduleExpiry();
    if (failed) {
      failed = false;
      notifyListeners();
    }
    final id = _subscriptionId;
    bool live = false;
    bool active() => current && id == _subscriptionId;
    void fail() {
      if (!active()) return;
      _timeout?.cancel();
      failed = true;
      notifyListeners();
      if (_reconnect?.isActive != true) {
        _reconnect = Timer(
          Duration(seconds: 1 << _failureCount.clamp(0, 5)),
          retry,
        );
        _failureCount++;
      }
    }

    _timeout = Timer(const Duration(seconds: 10), fail);
    if (!loaded) {
      _chat.cachedConversations().then(
        (cached) {
          if (active() && !live && cached.isNotEmpty) _accept(cached);
        },
        onError: (Object error) {
          Logs.messages.log('inbox cache unavailable: $error');
        },
      );
    }
    _sub = _chat.watchConversations().listen(
      (all) {
        if (!active()) return;
        _timeout?.cancel();
        live = true;
        _reconnect?.cancel();
        _failureCount = 0;
        _liveRevision++;
        _accept(all, live: true);
      },
      onError: (Object error) {
        Logs.messages.log('inbox unavailable: $error');
        fail();
      },
      onDone: fail,
    );
  }

  bool allowed(Conversation conv) =>
      conv.kind != 'support' &&
      !conv.id.startsWith('support_') &&
      conv.participants.contains(uid) &&
      !conv.isHiddenFor(uid) &&
      (conv.kind != 'direct' ||
          !_chat.blocked.contains(conv.otherParticipant(uid)));

  void _accept(List<Conversation> all, {bool live = false}) {
    final rooms = all.where(allowed).toList(growable: false);
    final active = room.value?.conversation;
    if (live && active != null) {
      final fresh = rooms.where((c) => c.id == active.id).firstOrNull;
      if (fresh != null) {
        _updateRoom(fresh);
      } else if (conversations.any((c) => c.id == active.id) ||
          !allowed(active)) {
        room.value = null;
      }
    }
    conversations = rooms;
    _scheduleExpiry();
    final changedState = !loaded || (failed && live);
    loaded = true;
    if (live) failed = false;
    if (changedState) {
      notifyListeners();
    } else {
      _publishRows();
    }
    _resolvePeers();
  }

  void _scheduleExpiry() {
    _expiry?.cancel();
    final now = DateTime.now();
    DateTime? next;
    for (final room in conversations) {
      final at = room.lastMessageExpiresAt;
      if (at != null && at.isAfter(now) && (next == null || at.isBefore(next)))
        next = at;
    }
    if (next == null) return;
    _expiry = Timer(next.difference(now), () {
      if (!current || !_visible) return;
      _publishRows();
      _scheduleExpiry();
    });
  }

  void _updateRoom(Conversation conversation) {
    final previous = room.value;
    // The embedded room listens to its own messages and permissions. Only
    // publish a workspace change when the identity shown by the pane changes.
    final old = previous?.conversation;
    if (old != null &&
        old.id == conversation.id &&
        old.kind == conversation.kind) {
      if (conversation.kind == 'direct') {
        final peer = peerOf(conversation);
        if (identical(previous?.peer, peer) ||
            previous?.peer['nickname'] == peer['nickname'] &&
                previous?.peer['avatar'] == peer['avatar'])
          return;
      } else if (old.name == conversation.name &&
          old.avatar == conversation.avatar &&
          old.verified == conversation.verified &&
          old.ownerId == conversation.ownerId &&
          old.description == conversation.description &&
          old.visibility == conversation.visibility &&
          old.subscriberCount == conversation.subscriberCount) {
        return;
      }
    }
    room.value = (
      conversation: conversation,
      peer: peerOf(conversation),
      profile:
          previous != null &&
          previous.conversation.id == conversation.id &&
          previous.profile,
    );
  }

  void openRoom(Conversation conversation) {
    if (!current || !allowed(conversation)) return;
    room.value = (
      conversation: conversation,
      peer: peerOf(conversation),
      profile: false,
    );
    notifyListeners();
  }

  void showProfile() {
    final active = room.value;
    if (active != null && active.conversation.kind == 'direct') {
      room.value = (
        conversation: active.conversation,
        peer: active.peer,
        profile: true,
      );
    }
  }

  void closeRoom() {
    final active = room.value;
    if (active != null && active.profile) {
      room.value = (
        conversation: active.conversation,
        peer: active.peer,
        profile: false,
      );
      return;
    }
    room.value = null;
    notifyListeners();
  }

  void _resolvePeers() {
    if (_resolveScheduled) return;
    _resolveScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _resolveScheduled = false;
      if (current && _visible) unawaited(_hydratePeers());
    });
  }

  Future<void> _hydratePeers() async {
    final id = _subscriptionId;
    final missing = <String>[];
    final candidates = query.isNotEmpty && archived
        ? conversations.where((c) => _chat.archived.contains(c.id))
        : results().rows;
    for (final c in candidates) {
      if (_archiveOnly && !_chat.archived.contains(c.id)) continue;
      final id = c.kind == 'direct' ? c.otherParticipant(uid) : c.lastSenderId;
      if (id.isNotEmpty &&
          id != uid &&
          !_peerCache.containsKey(id) &&
          !presence.contains(id) &&
          _pendingPeers.add(id))
        missing.add(id);
    }
    const batch = 30;
    for (var start = 0; start < missing.length; start += batch) {
      final ids = missing.sublist(
        start,
        (start + batch).clamp(0, missing.length),
      );
      List<InboxPeer> cards;
      try {
        cards = await _chat.memberInfos(ids);
      } catch (error) {
        Logs.messages.log('inbox profiles unavailable: $error');
        cards = const [];
      }
      if (!current || id != _subscriptionId) return;
      _pendingPeers.removeAll(ids);
      _updatePeers({
        for (final card in cards)
          if (!_peerCache.containsKey(card['uid'])) card['uid']!: card,
      });
    }
  }

  void _updatePeers(Map<String, InboxPeer> cards) {
    if (!current || !_visible) return;
    var changed = false;
    for (final entry in cards.entries) {
      final id = entry.key;
      if (_chat.blocked.contains(id)) continue;
      final card = entry.value;
      final old = _peerCache[id];
      if (old != null &&
          card.keys.every((key) => key == 'onlineUntil' || key == 'online' ||
              old[key] == card[key]) &&
          old.keys.every((key) => key == 'onlineUntil' || key == 'online' ||
              card.containsKey(key))) continue;
      _peerCache[id] = card;
      changed = true;
    }
    if (!changed) return;
    final active = room.value?.conversation;
    if (active != null && active.kind == 'direct' &&
        cards.containsKey(active.otherParticipant(uid))) _updateRoom(active);
    if (query.isEmpty) {
      feed.value++;
    } else {
      _publishRows();
    }
  }

  InboxPeer peerOf(Conversation conv) {
    if (conv.kind != 'direct') return nchatGroupPeer(conv);
    final uid = conv.otherParticipant(this.uid);
    final peer = _peerCache[uid] ?? {'uid': uid, 'nickname': uid};
    final nickname = _settings.text('nickname', room: conv.id);
    return nickname.isEmpty ? peer : {...peer, 'nickname': nickname};
  }

  int unreadOf(Conversation conv) {
    final count = conv.unread[uid] ?? 0;
    return count > 0
        ? count
        : _chat.unreadMarks.contains(conv.id)
        ? 1
        : 0;
  }

  bool matches(Conversation conv, int unread) {
    if ((!inChats && InboxSpace.of(conv) != space) ||
        _chat.archived.contains(conv.id) != archived ||
        !filter.matches(conv, unread, favorites: _favorites.ids) ||
        rules[_folderId]?.matches(conv) == false)
      return false;
    if (filter == NChatInboxFilter.contacts &&
        _chat.ignored.contains(conv.otherParticipant(uid)))
      return false;
    if (query.isEmpty) return true;
    final peer = conv.kind == 'direct' ? peerOf(conv) : null;
    return nchatMatchesQuery(
      conv,
      peer,
      _foldedQuery,
      uid: uid,
      showPreview: filter != NChatInboxFilter.contacts && previewOf(conv.id),
    );
  }

  InboxResults results() => _resultsCache ??= _collect();

  bool boardUnread(Conversation room) =>
      !_chat.muted.contains(room.id) &&
      BoardReads.unseen(uid, room.id, room.lastBoardAt);

  InboxResults _collect() {
    final showUnread = this.showUnread;
    final indicators = <InboxSpace, InboxIndicator>{};
    final kind = inChats ? null : space.discoveryKind;
    final joined = kind == null ? null : <String>{};
    final rows = <Conversation>[];
    final counts = <String, int>{};
    final pins = <String, Conversation>{};
    hasMore = false;
    final seen = _results.isEmpty ? null : <String>{uid};
    var unread = 0;
    var archivedUnread = 0;
    // ChatService already sorts cached and live rows by pin, then by recency.
    for (final conversation in conversations) {
      if (kind == conversation.kind) joined!.add(conversation.id);
      final count = unreadOf(conversation);
      if (_chat.archived.contains(conversation.id)) {
        archivedUnread += count;
      } else {
        final category = InboxSpace.of(conversation);
        final previous = indicators[category];
        final board = (previous?.board ?? false) || boardUnread(conversation);
        if (count > 0 && showUnread) {
          unread += count;
          for (final item in NChatInboxFilter.values) {
            if (item.matches(conversation, count, favorites: _favorites.ids)) {
              counts[item.name] = (counts[item.name] ?? 0) + count;
            }
          }
          for (final folder in folders) {
            if (rules[folder.id]!.matches(conversation))
              counts[folder.id] = (counts[folder.id] ?? 0) + count;
          }
        }
        if (count > 0 || (board && previous?.board != true)) {
          indicators[category] = (
            unread: (previous?.unread ?? 0) + (showUnread ? count : 0),
            board: board,
          );
        }
      }
      if (!matches(conversation, count)) continue;
      if (_chat.pinned.contains(conversation.id)) {
        pins[conversation.id] = conversation;
      } else if (rows.length < _window) {
        rows.add(conversation);
      } else {
        hasMore = true;
      }
      if (seen != null && conversation.kind == 'direct')
        seen.add(conversation.otherParticipant(uid));
    }
    if (pins.isNotEmpty)
      rows.insertAll(
        0,
        _chat.pinned.map((key) => pins[key]).whereType<Conversation>(),
      );
    if (showUnread && unread > 0) {
      indicators[InboxSpace.chats] = (
        unread: unread,
        board: indicators[InboxSpace.chats]?.board ?? false,
      );
    }
    final users = seen == null
        ? _results
        : _results
              .where((user) {
                final id = user['uid'];
                return id != null &&
                    id.isNotEmpty &&
                    seen.add(id) &&
                    !_chat.blocked.contains(id) &&
                    !_chat.ignored.contains(id);
              })
              .toList(growable: false);
    return (
      rows: rows,
      users: users,
      unread: unread,
      archivedUnread: showUnread ? archivedUnread : 0,
      counts: counts,
      pinned: pins.length,
      indicators: indicators,
      joined: joined ?? const {},
    );
  }

  void switchSpace(InboxSpace next) {
    if (space == next || archived || hidden.contains('space:${next.name}'))
      return;
    _rememberPosition();
    searchFocus.unfocus();
    if (space == InboxSpace.chats) {
      _chatFilter = filter;
      _chatFolder = _folderId;
    }
    space = next;
    filter = inChats ? _chatFilter : NChatInboxFilter.all;
    _folderId = inChats ? _chatFolder : null;
    refreshFolders();
    _resetResults();
  }

  void select(NChatInboxFilter next, {String? folder, bool archive = false}) {
    if (filter == next && _folderId == folder && archived == archive) return;
    _rememberPosition();
    filter = next;
    _folderId = folder;
    _archived = archive;
    if (folder != null) refreshFolders();
    _resetResults();
  }

  Future<void> newMessage() async {
    if (!current) return;
    _rememberPosition();
    search.clear();
    query = '';
    space = InboxSpace.chats;
    filter = NChatInboxFilter.contacts;
    _archived = false;
    _folderId = null;
    _resetResults();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (current && _visible && searchFocus.context != null)
        searchFocus.requestFocus();
    });
  }

  void started({InboxPeer? user, required bool archive}) {
    _rememberPosition();
    if (user != null) {
      space = InboxSpace.chats;
      _peerCache[user['uid']!] = user;
    }
    search.clear();
    query = '';
    filter = NChatInboxFilter.all;
    _archived = archive;
    _folderId = null;
    _resetResults();
  }

  void onSearch(String raw) {
    final q = nchatSearchQuery(raw);
    if (query == q) return;
    _rememberPosition();
    query = q;
    _resetResults();
  }

  void _resetResults() {
    final key = _category;
    final restore = query.isEmpty ? _offsets[key] : null;
    _window = restore?.window ?? _pageSize;
    if (scroll.hasClients && scroll.offset != 0) scroll.jumpTo(0);
    scheduleSearch();
    if (restore != null && restore.pixels > 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!current ||
            !_visible ||
            key != _category ||
            query.isNotEmpty ||
            !scroll.hasClients)
          return;
        scroll.jumpTo(
          restore.pixels.clamp(0.0, scroll.position.maxScrollExtent),
        );
      });
    }
    if (_visible && (query.isEmpty || archived && query.length >= 2))
      _resolvePeers();
  }

  void _cancelSearch() {
    _debounce?.cancel();
    _searchAbort?.complete();
    _searchAbort = null;
  }

  void scheduleSearch() {
    _cancelSearch();
    final id = ++_searchId;
    final q = query;
    _foldedQuery = q.toLowerCase();
    _results = const [];
    searchFailed = false;
    searching =
        !archived &&
        (all || contacts) &&
        !inviteQuery &&
        q.length <= 320 &&
        q.runes.length <= 160 &&
        q.characters.length >= 2;
    notifyListeners();
    if (!searching || !_visible) return;
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      if (!current) return;
      try {
        final abort = _searchAbort = Completer<void>();
        final page = await novaMemberCall(
          'nchatSearch',
          const Duration(seconds: 20),
          {'owner': uid, 'action': 'people', 'query': q},
          abortTrigger: abort.future,
        );
        if (!current || id != _searchId) return;
        final ids = (page['rows'] as List).whereType<String>().where(
          (id) => !_chat.blocked.contains(id) && !_chat.ignored.contains(id),
        );
        final found = await _chat.memberInfos(ids.toList());
        if (!current || id != _searchId) return;
        _searchAbort = null;
        _results = found;
        for (final user in found) {
          final uid = user['uid'];
          if (uid != null &&
              !_chat.blocked.contains(uid) &&
              !_chat.ignored.contains(uid))
            _peerCache[uid] = user;
        }
        searching = false;
        notifyListeners();
      } catch (error) {
        if (!current || id != _searchId) return;
        Logs.messages.log('inbox user search failed: $error');
        searchFailed = true;
        searching = false;
        notifyListeners();
      }
    });
  }
}

/// Chat preferences share the main box, but never the active account's key.
class InboxFavorites {
  InboxFavorites(this._box, String uid, {this.settings})
    : _key = 'chatFavorites:$uid';

  final NChatSettings? settings;
  bool _migrating = false;

  Future<void> migrate() async {
    final store = settings;
    if (store == null ||
        _migrating ||
        !_box.containsKey(_key) ||
        store.overridden('favorites'))
      return;
    final old = _box.get(_key) as List?;
    if (old == null || old.isEmpty) return;
    _migrating = true;
    try {
      await store.migrate({
        'favorites': old.whereType<String>().toSet().toList(),
      });
    } on HiveError catch (error) {
      Logs.messages.log(
        'Could not migrate legacy favorites: ${error.runtimeType}',
      );
    } finally {
      _migrating = false;
    }
  }

  final Box<dynamic> _box;
  final String _key;
  Set<String> ids = const {};

  void reload() {
    final store = settings;
    final list = store != null && store.overridden('favorites')
        ? store.list('favorites')
        : (_box.get(_key) as List?);
    ids = list == null ? const {} : list.whereType<String>().toSet();
  }

  Future<void> set(String id, bool value) async {
    reload();
    if (ids.contains(id) == value) return;
    final next = {...ids};
    value ? next.add(id) : next.remove(id);
    final store = settings;
    if (store == null) {
      await _box.put(_key, next.toList(growable: false));
    } else if (!await store.update({
      'favorites': next.toList(growable: false),
    })) {
      throw StateError('favorites_not_saved');
    }
    reload();
  }
}
