import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:collection/collection.dart';
import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show ValueChanged;
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/chatDiscussion.dart';
import 'package:kumaanime/core/messages/chatTimeline.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/social/clanModels.dart' show UserLevel;
import 'package:kumaanime/core/messages/nchatAccountService.dart';
import 'package:kumaanime/features/nchat/backup/restored_history.dart';
import 'package:kumaanime/features/nchat/invitations/space_link.dart';
import 'package:kumaanime/features/nchat/repositories/inbox_feed.dart';
import 'package:kumaanime/features/nchat/services/space_service.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/repositories/conversation_cache.dart';
import 'package:kumaanime/core/social/userIdentity.dart';

class ChatAccessDenied implements Exception {
  const ChatAccessDenied(this.peerUid);

  final String peerUid;

  @override
  String toString() => 'ChatAccessDenied($peerUid)';
}

class ChatService {
  ChatService._() {
    _settings.addListener(_adoptSettings);
  }
  final _settings = NChatSettings.instance;
  final _inboxCache = ConversationCache();

  static final ChatService instance = ChatService._();

  static const _archivedKey = 'chatArchived';
  static const _mutedKey = 'chatMuted';
  static const _blockedKey = 'chatBlocked';
  static const _pinnedKey = 'chatPinned';
  static const _foldersKey = 'chatFolders';
  static const _unreadMarksKey = 'chatUnreadMarks';
  static const _ignoredKey = 'chatIgnored';
  static const _wallpapersKey = 'chatWallpapers';
  static const _draftsKey = 'chatDrafts';
  static const _peerNamesKey = 'chat_peer_names';

  String? activeConversationId;

  Set<String> _archived = {};
  Set<String> _muted = const {};
  Map<String, int> _pinOrder = const {};
  Set<String> _blocked = {};
  Set<String> _pinned = {};
  Set<String> _ignored = {};
  Set<String> _unreadMarks = {};
  List<NChatFolder> _folders = [];
  Map<String, String> _drafts = {};
  final _dirtyDrafts = <String>{};
  final Map<String, String> _peerNames = {};
  final Map<String, Future<void>> _forwardInFlight = {};
  final Map<String, Future<Conversation>> _openConversationInFlight = {};
  bool _prefsLoaded = false;
  String _loadedPrefsUid = '';

  NovaStore get _db => NovaStore.instance;

  bool get available => uid != null;

  String? get uid {
    if (!FirebaseBootstrap.supportsMobile ||
        !FirebaseBootstrap.initialized ||
        !SocialService.instance.isOnline)
      return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null ||
        user.isAnonymous ||
        user.uid != SocialService.instance.uid)
      return null;
    return user.uid;
  }

  final _preferencesChanged = StreamController<void>.broadcast();
  final _draftChanged = StreamController<String>.broadcast();
  Stream<String> get draftChanges => _draftChanged.stream;

  Set<String> get archived => _archived;
  Set<String> get muted => _muted;
  Set<String> get blocked => _blocked;
  Set<String> get pinned => _pinned;
  Set<String> get ignored => _ignored;
  Set<String> get unreadMarks => _unreadMarks;
  List<NChatFolder> get folders => List<NChatFolder>.unmodifiable(_folders);

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  String _storageKey(String base) {
    final owner = uid ?? 'guest';
    return '$base:$owner';
  }

  Future<void> _loadPrefs() async {
    final owner = uid ?? 'guest';
    if (_prefsLoaded && _loadedPrefsUid == owner && _settings.loaded) return;
    final box = await _box();
    if ((uid ?? 'guest') != owner) return;
    Set<String> read(String key) => ((box.get(_storageKey(key)) as List?) ?? [])
        .map((e) => e.toString())
        .toSet();
    Map<String, String> readMap(String key) {
      final raw = box.get(_storageKey(key));
      final out = <String, String>{};
      if (raw is Map) {
        raw.forEach((k, v) {
          if (k == null || v == null) return;
          out[k.toString()] = v.toString();
        });
      }
      return out;
    }

    final me = uid;
    _settings.attach(box, me);
    _blocked = read(_blockedKey);
    _ignored = read(_ignoredKey);
    _drafts = readMap(_draftsKey);
    _dirtyDrafts.clear();
    _peerNames
      ..clear()
      ..addAll(readMap(_peerNamesKey));
    _loadedPrefsUid = owner;
    _prefsLoaded = true;
    _adoptSettings();
    final old = <String, dynamic>{
      for (final pair in {
        'archived': _archivedKey,
        'pinned': _pinnedKey,
        'unreadMarks': _unreadMarksKey,
      }.entries)
        if (box.containsKey(_storageKey(pair.value)))
          pair.key: read(pair.value).toList(),
      if (box.containsKey(_storageKey(_foldersKey)))
        'folders': (box.get(_storageKey(_foldersKey)) as List)
            .whereType<Map>()
            .map(NChatFolder.fromMap)
            .where((f) => f.id.isNotEmpty)
            .map((f) => f.toMap())
            .toList(),
    };
    final wallpapers = readMap(_wallpapersKey);
    final muted = read(_mutedKey);
    await _settings.migrate(old);
    for (final id in {...wallpapers.keys, ...muted}) {
      if (uid != me || _settings.owner != me) return;
      await _settings.migrate({
        if (wallpapers.containsKey(id)) 'wallpaper': wallpapers[id],
        if (muted.contains(id)) 'muteUntil': -1,
      }, room: id);
    }
  }

  Object? _folderSource;
  void _adoptSettings() {
    if (!_settings.loaded) {
      _prefsLoaded = false;
      _blocked = {};
      _ignored = {};
      _drafts = {};
      _peerNames.clear();
      _folderSource = null;
    } else if (_loadedPrefsUid != (_settings.owner ?? 'guest'))
      return;
    final pins = _settings.list('pinned');
    final archived = _settings.list('archived').toSet();
    final muted = _settings.muted;
    final unread = _settings.list('unreadMarks').toSet();
    final folders = _settings.value('folders') as List;
    final changed =
        !const IterableEquality<String>().equals(_pinned, pins) ||
        !const SetEquality<String>().equals(_archived, archived) ||
        !const SetEquality<String>().equals(_muted, muted) ||
        !const SetEquality<String>().equals(_unreadMarks, unread) ||
        !identical(_folderSource, folders);
    _archived = archived;
    _muted = muted;
    _unreadMarks = unread;
    _pinned = pins.toSet();
    _pinOrder = pins.asMap().map((index, id) => MapEntry(id, index));
    if (!identical(_folderSource, folders)) {
      _folderSource = folders;
      _folders = folders.whereType<Map>().map(NChatFolder.fromMap).toList();
    }
    if (changed) _preferencesChanged.add(null);
  }

  Future<void> _saveSettings(
    Map<String, dynamic> values, {
    String? room,
  }) async {
    if (_settings.owner != uid || !await _settings.update(values, room: room)) {
      _folderSource = null;
      _adoptSettings();
      throw FirebaseException(plugin: 'nchat', code: 'not-saved');
    }
  }

  Future<void> _savePref(String key, Set<String> value) async {
    final storageKey = _storageKey(key);
    _preferencesChanged.add(null);
    final box = await _box();
    await box.put(storageKey, value.toList());
  }

  Future<void> _saveMapPref(String key, Map<String, String> value) async {
    final storageKey = _storageKey(key);
    final box = await _box();
    await box.put(storageKey, Map<String, String>.from(value));
  }

  Future<void> _saveFolders() =>
      _saveSettings({'folders': _folders.map((f) => f.toMap()).toList()});

  Future<void> loadPrefs() => _loadPrefs();

  NovaCollection get _conversations => _db.collection('chats');

  String conversationIdWith(String otherUid) {
    final ids = [uid!, otherUid]..sort();
    return ids.join('_');
  }

  NovaCollection _blocksOf(String owner) =>
      _db.collection('users').doc(owner).collection('blocks');

  Future<void> _applyBlocks(String owner, NovaPage page) async {
    if (uid != owner || _loadedPrefsUid != owner || page.fromCache) return;
    final blocked = page.docs.map((doc) => doc.id).toSet();
    if (const SetEquality<String>().equals(_blocked, blocked)) return;
    _blocked = blocked;
    try {
      await _savePref(_blockedKey, blocked);
    } on HiveError catch (error) {
      Logs.messages.log('Block cache unavailable: ${error.runtimeType}');
    }
  }

  List<Conversation> _visibleConversations(
    Iterable<Conversation> values,
    String me,
  ) {
    final list = values
        .where(
          (c) =>
              c.participants.contains(me) &&
              !c.isHiddenFor(me) &&
              (c.kind != 'direct' ||
                  !_blocked.contains(c.otherParticipant(me))),
        )
        .toList();
    list.sort((a, b) {
      final order = (_pinOrder[a.id] ?? _pinned.length).compareTo(
        _pinOrder[b.id] ?? _pinned.length,
      );
      if (order != 0) return order;
      final time = (b.lastMessageAt?.microsecondsSinceEpoch ?? 0).compareTo(
        a.lastMessageAt?.microsecondsSinceEpoch ?? 0,
      );
      return time == 0 ? a.id.compareTo(b.id) : time;
    });
    return list;
  }

  InboxFeed? _feed;

  Stream<List<Conversation>> watchConversations() {
    final me = uid;
    final active = _feed;
    if (me != null && active != null && active.owner == me && !active.closed)
      return active.watch();
    if (active != null) unawaited(active.close());
    if (me == null) return Stream.value(const []);
    final next = _feed = InboxFeed(me, () => _watchConversations(me));
    return next.watch();
  }

  Stream<List<Conversation>> _watchConversations(String me) async* {
    await _loadPrefs();
    if (me != uid) return;
    final query = _conversations.where('participants', arrayContains: me);
    yield* Stream<List<Conversation>>.multi((listener) {
      final byId = <String, Conversation>{};
      var ready = false;
      void publish() {
        if (!ready || me != uid) return;
        final list = _visibleConversations(byId.values, me);
        listener.add(list);
      }

      final prefs = _preferencesChanged.stream.listen((_) => publish());
      final blocks = _blocksOf(me)
          .snapshots(serverOnly: true)
          .listen(
            (page) => unawaited(_applyBlocks(me, page)),
            onError: listener.addError,
          );
      final remote = query.snapshots().listen(
        (snapshot) {
          if (me != uid) {
            listener.close();
            return;
          }
          if (snapshot.fromCache && snapshot.docs.isEmpty) return;
          if (ready && snapshot.docChanges.isEmpty) return;
          final changes = <Conversation>[];
          final removed = <String>[];
          final reveal = <String>{};
          for (final change in snapshot.docChanges) {
            final doc = change.doc;
            if (change.type == NovaChangeType.removed) {
              byId.remove(doc.id);
              if (!snapshot.fromCache) {
                removed.add(doc.id);
                unawaited(_clearRoomCache(doc.id, me));
              }
            } else {
              final room = Conversation.fromMap(doc.data(), doc.id);
              byId[doc.id] = room;
              changes.add(room);
              if (!snapshot.fromCache &&
                  _archived.contains(room.id) &&
                  !_settings.flag('keepArchived') &&
                  room.lastSenderId != me &&
                  (room.lastMessageAt?.millisecondsSinceEpoch ?? 0) >
                      _settings.number('archivedAt', room: room.id) &&
                  (room.unread[me] ?? 0) > 0)
                reveal.add(room.id);
            }
          }
          if (!snapshot.fromCache) {
            unawaited(
              _inboxCache.write(me, changes, removed: removed, full: !ready),
            );
            if (reveal.isNotEmpty)
              unawaited(
                _settings.update({
                  'archived': _archived.difference(reveal).toList(),
                }),
              );
          }
          ready = true;
          publish();
        },
        onError: listener.addError,
        onDone: listener.close,
      );
      listener.onCancel = () async {
        await prefs.cancel();
        await blocks.cancel();
        await remote.cancel();
      };
    });
  }

  Future<List<Conversation>> fetchConversations() async {
    final me = uid;
    if (me == null) return const [];
    await _loadPrefs();
    if (me != uid) return const [];
    if (_feed?.owner != me || _feed!.closed) {
      await _applyBlocks(me, await _blocksOf(me).get(serverOnly: true));
    }
    final snap = await _conversations
        .where('participants', arrayContains: me)
        .get(serverOnly: true);
    if (me != uid) return const [];
    final list = _visibleConversations(
      snap.docs.map((doc) => Conversation.fromMap(doc.data(), doc.id)),
      me,
    );
    if (_feed?.closed != false || _feed?.owner != me) {
      await _inboxCache.write(me, list, full: true);
    }
    return me == uid ? list : const [];
  }

  Stream<Conversation?> watchConversation(String convId) {
    final me = uid;
    if (me == null) return Stream.value(null);
    return _conversations
        .doc(convId)
        .snapshots()
        .where((snap) => me == uid && (snap.exists || !snap.fromCache))
        .map(
          (snap) =>
              snap.exists ? Conversation.fromMap(snap.data()!, snap.id) : null,
        );
  }

  Future<List<Conversation>> cachedConversations() async {
    final me = uid;
    if (me == null) return const [];
    await _loadPrefs();
    final box = await _box();
    if (me != uid) return const [];
    return _visibleConversations(_inboxCache.read(box, me), me);
  }

  Future<void> _clearRoomCache(String id, String owner) async {
    try {
      final box = await _box();
      await box.delete('chat_cache_$id:$owner');
      await RestoredHistory.clear(owner, id);
    } on HiveError catch (error) {
      Logs.messages.log('Message cache unavailable: $error');
    }
  }

  Future<Conversation> openConversationWith(String otherUid) async {
    if (!available || uid == null || uid!.isEmpty) {
      throw StateError('Chat tidak tersedia');
    }
    if (otherUid.isEmpty || otherUid == uid || otherUid.contains('/')) {
      throw ChatAccessDenied(otherUid);
    }
    final convId = conversationIdWith(otherUid);
    final existing = _openConversationInFlight[convId];
    if (existing != null) return existing;
    late final Future<Conversation> pending;
    pending = _openConversation(otherUid, convId).whenComplete(() {
      if (identical(_openConversationInFlight[convId], pending)) {
        _openConversationInFlight.remove(convId);
      }
    });
    _openConversationInFlight[convId] = pending;
    return pending;
  }

  Future<Conversation> _openConversation(String otherUid, String convId) async {
    final ref = _conversations.doc(convId);
    final me = uid!;
    final participants = <String>[me, otherUid]..sort();
    final localNow = DateTime.now();
    try {
      return await _db.runTransaction<Conversation>((transaction) async {
        final snap = await transaction.get(ref);
        final current = snap.data();
        if (snap.exists && current != null) {
          return Conversation.fromMap(current, convId);
        }
        transaction.set(ref, {
          'participants': participants,
          'kind': 'direct',
          'lastMessage': '',
          'lastMessageType': '',
          'lastSenderId': '',
          'lastMessageAt': NovaField.serverTimestamp(),
          'unread': {me: 0, otherUid: 0},
          'pinnedMessageIds': <String>[],
          'hiddenFor': <String>[],
        });
        Logs.messages.log('created conversation $convId');
        return Conversation(
          id: convId,
          participants: participants,
          kind: 'direct',
          lastMessageAt: localNow,
          unread: {me: 0, otherUid: 0},
        );
      });
    } on FirebaseException catch (err) {
      if (err.code == 'permission-denied') {
        throw ChatAccessDenied(otherUid);
      }
      rethrow;
    }
  }

  String normalizeCommunitySlug(String value) => _normalizeCommunitySlug(value);

  bool isValidCommunitySlug(String slug) =>
      _validCommunitySlug(_normalizeCommunitySlug(slug));

  Future<bool> isCommunitySlugAvailable(String slug) async {
    final clean = _normalizeCommunitySlug(slug);
    if (!_validCommunitySlug(clean)) return false;
    if (!available) return false;
    try {
      final snap = await _db.collection('nchat_slugs').doc(clean).get();
      return !snap.exists;
    } catch (err) {
      Logs.messages.log('slug availability check failed: $err');
      return false;
    }
  }

  String _normalizeCommunitySlug(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9_-]'), '');

  bool _validCommunitySlug(String slug) {
    if (!RegExp(r'^[a-z0-9](?:[a-z0-9_-]{1,30})?[a-z0-9]$').hasMatch(slug)) {
      return false;
    }
    if (UsernamePolicy.isReserved(slug) ||
        UsernamePolicy.isInappropriate(slug) ||
        slug.contains('official') ||
        slug.contains('kumanime') ||
        slug == 'nchat') {
      return false;
    }
    return true;
  }

  Future<Conversation> createCommunity({
    required String name,
    required String kind,
    String description = '',
    String avatar = '',
    String banner = '',
    String visibility = 'private',
    String publicSlug = '',
    String welcome = '',
    String rules = '',
    String theme = '',
    bool verification = false,
    List<String> interests = const [],
  }) async {
    final slug = _normalizeCommunitySlug(publicSlug);
    if (visibility == 'public' && !_validCommunitySlug(slug))
      throw ArgumentError('Slug publik tidak valid');
    final result = await SpaceService.call(
      'create',
      data: {
        'kind': kind,
        'name': name,
        'description': description,
        'visibility': visibility,
        'avatar': avatar,
        'banner': banner,
        'publicSlug': slug,
        'welcome': welcome,
        'rules': rules,
        'theme': theme,
        'interests': interests,
        'verification': verification,
      },
    );
    return Conversation.fromMap(result, result['id'] as String);
  }

  Future<void> updateCommunity(
    String conversationId, {
    String? name,
    String? description,
    String? avatar,
    String? banner,
    String? visibility,
    String? publicSlug,
    String? welcome,
    String? rules,
    String? theme,
    bool? verification,
    List<String>? interests,
  }) async {
    await SpaceService.call(
      'update',
      id: conversationId,
      data: {
        if (name != null) 'name': name,
        if (description != null) 'description': description,
        if (avatar != null) 'avatar': avatar,
        if (banner != null) 'banner': banner,
        if (visibility != null) 'visibility': visibility,
        if (publicSlug != null)
          'publicSlug': _normalizeCommunitySlug(publicSlug),
        if (welcome != null) 'welcome': welcome,
        if (rules != null) 'rules': rules,
        if (theme != null) 'theme': theme,
        if (verification != null) 'verification': verification,
        if (interests != null) 'interests': interests,
      },
    );
  }

  Future<void> deleteCommunity(String conversationId) async {
    await SpaceService.call('delete', id: conversationId);
  }

  Future<Conversation?> resolveInvite(String raw) async {
    final link = SpaceLink.parse(raw);
    if (!available || link == null) return null;
    try {
      final preview = await SpaceService.call(
        'preview',
        data: {'key': link.key, 'private': link.isPrivate},
      );
      return Conversation.fromMap(preview, preview['id'] as String);
    } on Exception catch (error) {
      Logs.messages.log('Invite lookup failed: ${error.runtimeType}');
      return null;
    }
  }

  Future<Conversation> openDiscussion(NChatShareData title) async {
    final me = uid;
    if (me == null) throw StateError('Not signed in');
    final id = discussionId(title);
    await SpaceService.call(
      'discussion',
      id: id,
      data: {'topic': title.toMap()},
    );
    final room = await getConversation(id);
    if (room == null ||
        me != uid ||
        !room.isDiscussion ||
        !room.participants.contains(me))
      throw ChatAccessDenied(id);
    return room;
  }

  Future<void> leaveCommunity(String conversationId) async {
    await SpaceService.call('leave', id: conversationId);
  }

  Stream<Map<String, Map<String, String>>> watchMemberCards(List<String> ids) {
    final owner = uid;
    if (owner == null || ids.isEmpty) return Stream.value(const {});
    return _db
        .collection('users')
        .where(NovaField.documentId, whereIn: ids)
        .snapshots(serverOnly: true)
        .where((_) => owner == uid)
        .map((snapshot) {
          final cards = {
            for (final doc in snapshot.docs)
              doc.id: _userCard(doc.id, doc.data()),
          };
          for (final id in ids) {
            if (!cards.containsKey(id)) SocialService.instance.redactUserProfile(id);
          }
          return cards;
        }).handleError((Object error, StackTrace stack) {
          if (owner == uid && error is FirebaseException &&
              const {'permission-denied', 'unauthenticated'}.contains(error.code)) {
            for (final id in ids) {
              SocialService.instance.redactUserProfile(id);
            }
          }
          Error.throwWithStackTrace(error, stack);
        });
  }

  Future<Map<String, Map<String, String>>> _memberCards(
    List<String> ids, {
    bool throwOnError = false,
  }) async {
    final me = uid;
    if (me == null || ids.isEmpty) return const {};
    final cards = <String, Map<String, String>>{};
    try {
      for (final batch in ids.slices(30)) {
        final snap = await _db
            .collection('users')
            .where(NovaField.documentId, whereIn: batch)
            .get(serverOnly: throwOnError);
        if (me != uid) return const {};
        for (final doc in snap.docs) {
          cards[doc.id] = _userCard(doc.id, doc.data());
        }
      }
    } catch (err) {
      Logs.messages.log("memberInfos failed: $err");
      if (throwOnError) rethrow;
      return const {};
    }
    return cards;
  }

  Future<List<Map<String, String>>> memberInfos(
    List<String> uids, {
    bool throwOnError = false,
  }) async {
    final unique = uids.where(SocialService.validProfileUid).toSet().toList();
    final cards = await _memberCards(unique, throwOnError: throwOnError);
    return [
      for (final id in unique)
        if (cards.containsKey(id)) cards[id]!,
    ];
  }

  Future<Conversation?> getConversation(
    String conversationId, {
    bool throwOnError = false,
  }) async {
    final me = uid;
    if (me == null) return null;
    try {
      final snap = await _conversations
          .doc(conversationId)
          .get(serverOnly: throwOnError);
      if (me != uid || !snap.exists) return null;
      return Conversation.fromMap(snap.data()!, snap.id);
    } on FirebaseException catch (error) {
      Logs.messages.log('Conversation unavailable: ${error.code}');
      if (throwOnError) rethrow;
      return null;
    }
  }

  Future<Conversation?> resolvePublicCommunity(String slug) async {
    final clean = _normalizeCommunitySlug(slug);
    if (!available || clean.isEmpty) return null;
    final preview = await resolveInvite('https://n.chat/$clean');
    return preview?.visibility == 'public' ? preview : null;
  }

  void _hydrateSenders(Iterable<ChatMessage> rows, String owner) {
    unawaited(
      SocialService.instance.hydrateUserProfiles(
        rows
            .where((m) => !m.isHiddenFor(owner) && nchatEventOf(m) == null)
            .map((m) => m.senderId),
      ),
    );
  }

  ChatTimeline timeline(
    String convId, {
    DateTime? clearedAt,
    bool hydrateSenders = false,
  }) {
    final me = uid;
    if (me == null) throw ChatAccessDenied(convId);
    return ChatTimeline(
      owner: me,
      clearedAt: clearedAt,
      older: (cursor) => RestoredHistory.older(
        me,
        convId,
        before: cursor.time,
        beforeId: cursor.id,
      ),
      watch: (after, through) {
        var query = _conversations
            .doc(convId)
            .collection('messages')
            .orderBy('createdAt', descending: true)
            .orderBy(NovaField.documentId, descending: true);
        if (clearedAt != null) {
          query = query.where(
            'createdAt',
            isGreaterThan: Timestamp.fromDate(clearedAt),
          );
        }
        if (after != null)
          query = query.startAfter([Timestamp.fromDate(after.time), after.id]);
        query = through == null
            ? query.limit(ChatTimeline.pageSize)
            : query.endAt([Timestamp.fromDate(through.time), through.id]).limit(ChatTimeline.windowLimit);
        var parsed = <Map<String, dynamic>, ChatMessage>{};
        return query.snapshots().where((_) => uid == me).map((snap) {
          final next = <Map<String, dynamic>, ChatMessage>{};
          final changed = <ChatMessage>[];
          final rows = snap.docs.map((doc) {
            final data = doc.data();
            final existing = parsed[data];
            final row = existing ?? ChatMessage.fromMap(data, doc.id);
            if (existing == null) changed.add(row);
            return next[data] = row;
          }).toList(growable: false);
          if (hydrateSenders && changed.isNotEmpty) _hydrateSenders(changed, me);
          parsed = next;
          if (!snap.fromCache) {
            if (after == null) unawaited(_cacheMessages(convId, me, rows));
            if (changed.isNotEmpty) unawaited(_refreshHistory(me, convId, changed));
          }
          return ChatPage(rows, fromCache: snap.fromCache);
        });
      },
    );
  }

  Future<void> _refreshHistory(
    String owner,
    String room,
    List<ChatMessage> rows,
  ) async {
    try {
      if (rows.any(
        (r) => r.createdAt == null && (r.deleted || r.isHiddenFor(owner)),
      )) {
        await RestoredHistory.clear(owner, room);
      } else {
        await RestoredHistory.refresh(owner, room, rows);
      }
    } on HiveError {
      Logs.messages.log('Restored history unavailable');
    } on Exception catch (error) {
      Logs.messages.log('History refresh: ${error.runtimeType}');
    }
  }

  Future<List<ChatMessage>> cachedMessages(
    String convId, {
    bool hydrateSenders = false,
    void Function()? onEmpty,
  }) async {
    final me = uid;
    if (me == null) return const [];
    final box = await _box();
    if (me != uid) return const [];
    final raw = box.get('chat_cache_$convId:$me') as List?;
    final rows = (raw ?? const [])
        .whereType<Map>()
        .map(
          (e) => ChatMessage.fromMap(
            Map<String, dynamic>.from(e),
            (e['id'] ?? '').toString(),
          ),
        )
        .where((message) => !message.isHiddenFor(me))
        .toList();
    try {
      if (rows.length < ChatTimeline.pageSize) {
        final last = rows.lastOrNull;
        final restored = await RestoredHistory.older(
          me,
          convId,
          before: last?.createdAt,
          beforeId: last?.id,
          limit: ChatTimeline.pageSize - rows.length,
        );
        if (me != uid) return const [];
        if (restored.isNotEmpty) {
          final known = rows.map((r) => r.id).toSet();
          rows.addAll(restored.where((r) => known.add(r.id)));
        }
      }
      if (raw != null && raw.isEmpty && rows.isEmpty) onEmpty?.call();
    } on HiveError {
      Logs.messages.log('Restored history unavailable');
    } on Exception catch (error) {
      Logs.messages.log('History cache: ${error.runtimeType}');
    }
    if (me != uid) return const [];
    if (hydrateSenders) _hydrateSenders(rows, me);
    return rows;
  }

  Future<void> _cacheMessages(
    String convId,
    String owner,
    List<ChatMessage> list,
  ) async {
    try {
      final box = await _box();
      await box.put(
        'chat_cache_$convId:$owner',
        list
            .where((m) => !m.isHiddenFor(owner))
            .take(ChatTimeline.pageSize)
            .map((m) {
              final row = m.toMap()..['id'] = m.id;
              if (m.replyToId.isNotEmpty) {
                row.remove('replyPreview');
                row.remove('replySenderName');
                row.remove('replySenderId');
              }
              return row;
            })
            .toList(),
      );
    } on HiveError catch (error) {
      Logs.messages.log('Message cache unavailable: $error');
    }
  }

  Future<String?> sendText(
    String convId,
    String text, {
    ChatMessage? replyTo,
    String replySenderName = '',
    String? clientMessageId,
  }) async {
    if (text.trim().isEmpty) return null;
    return _sendMessage(convId, {
      'type': 'text',
      'text': text.trim(),
      if (replyTo != null) ...{
        'replyToId': replyTo.id,
        if (replyTo.expiresAt == null)
          'replyPreview': String.fromCharCodes(
            replyTo.preview.runes.take(2000),
          ),
        'replySenderName': String.fromCharCodes(
          replySenderName.trim().runes.take(80),
        ),
      },
    }, clientMessageId: clientMessageId);
  }

  Future<String> sendMedia(
    String convId,
    MessageType type,
    String mediaUrl, {
    String caption = '',
    int durationMs = 0,
    List<int> waveform = const [],
    ChatMessage? replyTo,
    String replySenderName = '',
    String clientMessageId = '',
    String albumId = '',
    Map<String, dynamic> sticker = const {},
  }) {
    return _sendMessage(convId, {
      'type': type.name,
      if (type == MessageType.sticker)
        for (final key in const ['stickerId', 'packId', 'assetVersion', 'format', 'animated', 'width', 'height', 'thumbnail'])
          if (sticker[key] != null) key: sticker[key],
      if (albumId.isNotEmpty) 'albumId': albumId,
      if (replyTo != null && replySenderName.isNotEmpty)
        'replySenderName': String.fromCharCodes(replySenderName.runes.take(80)),
      'text': caption,
      'mediaUrl': mediaUrl,
      if (replyTo != null) ...{
        'replyToId': replyTo.id,
        if (replyTo.expiresAt == null)
          'replyPreview': String.fromCharCodes(
            replyTo.preview.runes.take(2000),
          ),
      },
      if (durationMs > 0) 'duration': (durationMs / 1000).round(),
      if (waveform.isNotEmpty) 'waveform': waveform,
    }, clientMessageId: clientMessageId);
  }

  Future<String> sendRich(String convId, ChatMessage message) =>
      _sendMessage(convId, {
        ...message.extras,
        'type': 'text',
        'text': message.text,
        if (message.replyToId.isNotEmpty) ...{
          'replyToId': message.replyToId,
          'replyPreview': message.replyPreview,
        },
      }, clientMessageId: message.id);

  Future<String> _sendMessage(
    String convId,
    Map<String, dynamic> message, {
    String? clientMessageId,
  }) async {
    if (uid == null) throw ChatAccessDenied(convId);
    final operation = clientMessageId?.trim();
    final result = await SpaceService.message('send', convId, {
      'message': message,
      'clientMessageId': operation == null || operation.isEmpty
          ? _conversations.doc().id
          : operation,
    });
    return result['id'] as String;
  }

  Future<void> editMessage(String convId, String msgId, String newText) async {
    await SpaceService.message('edit', convId, {
      'msgId': msgId,
      'text': newText,
    });
  }

  Future<void> deleteMessagesForEveryone(
    String convId,
    List<String> ids, {
    String reason = '',
  }) async {
    final me = uid;
    for (final batch in ids.toSet().toList().slices(150)) {
      if (me == null || me != uid) throw ChatAccessDenied(convId);
      await SpaceService.message('delete', convId, {
        'ids': batch,
        if (reason.isNotEmpty) 'reason': reason,
      });
      await _clearRoomCache(convId, me);
    }
  }

  Future<void> deleteConversationForMe(String convId) =>
      _clear(convId, hide: true);

  Future<void> clearHistory(String convId) => _clear(convId, hide: false);

  Future<void> _clear(String convId, {required bool hide}) async {
    final me = uid;
    if (me == null) throw ChatAccessDenied(convId);
    await _conversations.doc(convId).update({
      'clearedAt.$me': NovaField.serverTimestamp(),
      'unread.$me': 0,
      if (hide) 'hiddenFor': NovaField.arrayUnion([me]),
    });
    final box = await _box();
    await box.delete('chat_cache_$convId:$me');
    await RestoredHistory.clear(me, convId);
    if (uid == me) await setUnreadMark(convId, false);
  }

  Future<void> hideMessagesForMe(String convId, List<String> ids) async {
    final me = uid;
    if (me == null) throw ChatAccessDenied(convId);
    final messages = _conversations.doc(convId).collection('messages');
    for (final chunk in ids.toSet().toList().slices(400)) {
      if (me != uid) throw ChatAccessDenied(convId);
      final batch = _db.batch();
      for (final id in chunk) {
        batch.update(messages.doc(id), {
          'hiddenFor': NovaField.arrayUnion([me]),
        });
      }
      await batch.commit();
      await _clearRoomCache(convId, me);
    }
  }

  Future<void> toggleReaction(String convId, String msgId, String emoji) async {
    await SpaceService.message('reaction', convId, {
      'msgId': msgId,
      'emoji': emoji,
    });
  }

  Future<Map<String, ChatMessage>> fetchMessageHits(
    String convId,
    Set<String> ids,
  ) async {
    final me = uid;
    if (me == null || ids.isEmpty) return const {};
    final messages = _conversations.doc(convId).collection('messages');
    final result = <String, ChatMessage>{};
    for (final batch in ids.toList().slices(30)) {
      final page = await messages
          .where(NovaField.documentId, whereIn: batch)
          .get(serverOnly: true);
      if (me != uid) return const {};
      for (final doc in page.docs) {
        final row = ChatMessage.fromMap(doc.data(), doc.id);
        if (!row.deleted && !row.isHiddenFor(me)) result[row.id] = row;
      }
    }
    return result;
  }

  Stream<List<ChatMessage>> watchPinnedMessages(
    String convId,
    List<String> ids,
  ) {
    final me = uid;
    if (me == null || ids.isEmpty) return Stream.value(const []);
    return _conversations
        .doc(convId)
        .collection('messages')
        .where(NovaField.documentId, whereIn: ids)
        .snapshots()
        .where((_) => uid == me)
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => ChatMessage.fromMap(doc.data(), doc.id))
              .where((row) => !row.deleted && !row.isHiddenFor(me))
              .toList(growable: false),
        );
  }

  Future<void> togglePin(String convId, String msgId, {bool? pinned}) async {
    await SpaceService.message('pin', convId, {
      'msgId': msgId,
      if (pinned != null) 'pinned': pinned,
    });
  }

  Future<void> unpinAll(String convId) async {
    await SpaceService.message('unpinAll', convId, const {});
  }

  Future<void> setRecording(String convId, bool recording) =>
      _activity(convId, 'recording', recording);
  Future<void> setTyping(String convId, bool typing) =>
      _activity(convId, 'typing', typing);
  Future<void> _activity(String convId, String kind, bool typing) async {
    if (typing && !_settings.flag('typing', room: convId)) return;
    final me = uid;
    if (me == null) return;
    try {
      await _conversations.doc(convId).update({
        '$kind.$me': typing ? NovaField.serverTimestamp() : NovaField.delete(),
      });
    } on FirebaseException catch (error) {
      Logs.messages.log('Typing unavailable: ${error.code}');
    }
  }

  Future<void> markDelivered(Conversation room) async {
    final me = uid;
    final last = room.lastMessageAt;
    if (me == null ||
        last == null ||
        room.lastSenderId == me ||
        room.lastSenderId.isEmpty ||
        (room.unread[me] ?? 0) == 0 ||
        room.kind == 'support')
      return;
    final previous = room.lastDelivered[me];
    if (previous != null && !previous.isBefore(last)) return;
    try {
      await _conversations.doc(room.id).update({
        'lastDelivered.$me': Timestamp.fromDate(last),
      });
    } on FirebaseException catch (error) {
      Logs.messages.log('Delivery acknowledgement failed: ${error.code}');
    }
  }

  /// A rendered snapshot may be older than the transaction. Do not clear a
  /// newer incoming message that has not reached the visible viewport yet.
  Future<void> markRead(
    String convId, {
    DateTime? through,
    String? messageId,
  }) async {
    final me = uid;
    if (me == null) return;
    final ref = _conversations.doc(convId);
    final matched = await _db.runTransaction<bool>((tx) async {
      final snapshot = await tx.get(ref);
      if (!snapshot.exists || me != uid) return false;
      final room = Conversation.fromMap(snapshot.data()!, convId);
      final last = room.lastMessageAt;
      if (last == null ||
          !room.participants.contains(me) ||
          (through != null && last.isAfter(through)) ||
          (messageId != null &&
              messageId.isNotEmpty &&
              messageId != room.lastMessageId))
        return false;
      if ((room.unread[me] ?? 0) == 0 &&
          room.lastRead[me]?.isBefore(last) == false)
        return true;
      final account = NChatAccountService.instance;
      tx.update(ref, {
        'unread.$me': 0,
        if (account.isLoadedFor(me) && account.prefs.sendReadReceipts)
          'lastRead.$me': Timestamp.fromDate(last),
        'lastDelivered.$me': Timestamp.fromDate(last),
      });
      return true;
    });
    if (matched && me == uid && _unreadMarks.contains(convId))
      await setUnreadMark(convId, false);
  }

  Future<void> _setMembership(String field, String id, bool enabled) async {
    final me = uid;
    if (id.isEmpty || me == null) return;
    await _loadPrefs();
    if (me != uid) return;
    final set = _settings.list(field).toSet();
    if (enabled ? set.add(id) : set.remove(id))
      await _saveSettings({field: set.toList()});
  }

  Future<void> setArchived(String convId, bool value) async {
    final me = uid;
    await _loadPrefs();
    if (me == null || me != uid || _archived.contains(convId) == value) return;
    if (value)
      await _saveSettings({
        'archivedAt': DateTime.now().millisecondsSinceEpoch,
      }, room: convId);
    if (me == uid) await _setMembership('archived', convId, value);
  }

  Future<void> setPinnedConversation(String convId, bool value) =>
      _setMembership('pinned', convId, value);

  Future<void> reorderPinned(List<String> ids) async {
    await _loadPrefs();
    final moved = ids.toSet();
    if (!moved.every(_pinned.contains)) return;
    final ordered = moved.iterator;
    await _saveSettings({
      'pinned': [
        for (final id in _pinned)
          if (moved.contains(id) && ordered.moveNext()) ordered.current else id,
      ],
    });
  }

  Future<void> reorderFolders(List<String> ids) async {
    await _loadPrefs();
    final current = {for (final f in _folders) f.id: f};
    if (ids.length != current.length ||
        !const SetEquality<String>().equals(ids.toSet(), current.keys.toSet()))
      return;
    await _saveSettings({
      'folders': [for (final id in ids) current[id]!.toMap()],
    });
  }

  Future<({List<ChatMessage> rows, ChatCursor? next})> searchMessagePage(
    String convId,
    String query, {
    DateTime? clearedAt,
    ChatCursor? after,
  }) async {
    final me = uid;
    final needle = query.trim().toLowerCase();
    if (me == null || needle.isEmpty)
      return (rows: const <ChatMessage>[], next: null);
    var page = _conversations
        .doc(convId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .orderBy(NovaField.documentId, descending: true);
    if (clearedAt != null)
      page = page.where(
        'createdAt',
        isGreaterThan: Timestamp.fromDate(clearedAt),
      );
    if (after != null)
      page = page.startAfter([Timestamp.fromDate(after.time), after.id]);
    const size = 200;
    final snap = await page.limit(size).get();
    if (me != uid) throw ChatAccessDenied(convId);
    final matches = <ChatMessage>[];
    for (final doc in snap.docs) {
      final data = doc.data();
      if (!(data['text'] ?? '').toString().toLowerCase().contains(needle) &&
          !(data['fileName'] ?? '').toString().toLowerCase().contains(needle))
        continue;
      final row = ChatMessage.fromMap(data, doc.id);
      if (!row.deleted && !row.isHiddenFor(me)) matches.add(row);
    }
    final cursor = snap.size == size
        ? snap.docs.last.data()['createdAt']
        : null;
    return (
      rows: matches,
      next: cursor is Timestamp
          ? (time: cursor.toDate(), id: snap.docs.last.id)
          : null,
    );
  }

  Future<List<ChatMessage>> searchMessages(
    String convId,
    String query, {
    DateTime? clearedAt,
  }) async =>
      (await searchMessagePage(convId, query, clearedAt: clearedAt)).rows;

  Future<void> setMuted(String convId, bool value, {Duration? duration}) async {
    final me = uid;
    await _loadPrefs();
    if (me == null || me != uid) return;
    final until = duration == null
        ? -1
        : DateTime.now().add(duration).millisecondsSinceEpoch;
    await _saveSettings({'muteUntil': value ? until : null}, room: convId);
  }

  Future<void> blockUser(String targetUid, bool value) async {
    final owner = uid;
    if (owner == null) throw ChatAccessDenied(targetUid);
    await _loadPrefs();
    await SocialService.instance.changeFriendship(
      owner,
      targetUid,
      value ? FriendAction.block : FriendAction.unblock,
    );
    if (owner != uid || owner != _loadedPrefsUid) return;
    value ? _blocked.add(targetUid) : _blocked.remove(targetUid);
    await _savePref(_blockedKey, _blocked);
  }

  Stream<bool> watchBlockedBy(String targetUid) {
    final me = uid;
    if (me == null) return Stream.value(true);
    return _blocksOf(targetUid)
        .doc(me)
        .snapshots(serverOnly: true)
        .where((_) => me == uid)
        .map((doc) => doc.exists)
        .distinct();
  }

  Future<void> reportMessage(String convId, String msgId, String reason) async {
    await SpaceService.call(
      'report',
      id: convId,
      data: {'msgId': msgId, 'reason': reason},
    );
  }

  Future<List<Map<String, String>>> searchUsers(
    String query, {
    bool throwOnError = false,
  }) async {
    if (!available || query.trim().isEmpty) return [];
    try {
      final q = query.trim();
      final upper = "$q\uf8ff";
      final results = await Future.wait([
        _db
            .collection('users')
            .where(UserFields.displayName, isGreaterThanOrEqualTo: q)
            .where(UserFields.displayName, isLessThan: upper)
            .limit(20)
            .get(serverOnly: throwOnError),
        _db
            .collection('users')
            .where(UserFields.username, isGreaterThanOrEqualTo: q)
            .where(UserFields.username, isLessThan: upper)
            .limit(20)
            .get(serverOnly: throwOnError),
        _db
            .collection('users')
            .where(UserFields.nickname, isGreaterThanOrEqualTo: q)
            .where(UserFields.nickname, isLessThan: upper)
            .limit(20)
            .get(serverOnly: throwOnError),
      ]);
      final merged = <Map<String, String>>[];
      final seen = <String>{};
      for (final snap in results) {
        for (final d in snap.docs) {
          if (d.id == uid || !seen.add(d.id)) continue;
          merged.add(_userCard(d.id, d.data()));
          if (merged.length >= 20) return merged;
        }
      }
      return merged;
    } catch (err) {
      Logs.messages.log("searchUsers failed: $err");
      if (throwOnError) rethrow;
      return [];
    }
  }

  Map<String, String> _userCard(String docId, Map<dynamic, dynamic> data, {bool remember = true}) {
    final profileData = data is Map<String, dynamic>
        ? data
        : Map<String, dynamic>.from(data);
    final founder = UserIdentity.isFounder(data);
    final verified = UserIdentity.isVerified(data);
    final profile = remember
        ? SocialService.instance.rememberUserProfile(docId, data) ?? UserProfile()
        : UserProfile.fromMap(data);
    final membership = UserLevel.fromMap(docId, profileData);
    return {
      'uid': docId,
      'nickname': profile.resolvedName.isEmpty ? docId : profile.resolvedName,
      'username': profile.username,
      'avatar': profile.avatar,
      'status': profile.visibleStatus,
      'badge': UserRead.str(data, UserFields.badge),
      'role': UserRead.str(data, UserFields.role),
      'decoration': profile.avatarDecorationId,
      'frame': profile.avatarFrameId,
      if (data.containsKey('online'))
        'online': nchatOnline(profileData).toString(),
      'onlineUntil': nchatOnlineUntil(profileData)?.toIso8601String() ?? '',
      'verified': verified ? 'true' : 'false',
      'founder': founder ? 'true' : 'false',
      'level': membership.level.toString(),
      'clanId': membership.clanId ?? '',
      'clanTag': membership.clanTag,
      if (membership.clanRole case final role?) 'clanRole': role.name,
    };
  }

  Future<Map<String, Map<String, String>>> peerCards(
    Iterable<String> ids,
  ) async {
    final unique = ids.where(SocialService.validProfileUid).toSet().toList();
    final cards = await _memberCards(unique);
    for (final entry in cards.entries) {
      _rememberPeerName(entry.key, entry.value['nickname'] ?? '');
    }
    if (cards.isNotEmpty) unawaited(_savePeerNames());
    return cards;
  }

  Future<Map<String, String>> peerInfo(String targetUid) async {
    if (!available) return _userCard(targetUid, const {});
    try {
      final snap = await _db.collection('users').doc(targetUid).get();
      final card = _userCard(targetUid, snap.data() ?? {});
      _rememberPeerName(targetUid, card['nickname'] ?? '');
      unawaited(_savePeerNames());
      return card;
    } catch (_) {
      return _userCard(targetUid, const {});
    }
  }

  Stream<Map<String, dynamic>?> watchPresence(
    String targetUid, {
    ValueChanged<Map<String, String>>? onCard,
  }) {
    final owner = uid;
    if (owner == null) return Stream.value(null);
    return SocialService.instance.watchProfileDocument(targetUid)
        .where((_) => owner == uid)
        .map((data) {
          onCard?.call(_userCard(targetUid, data ?? const {}, remember: false));
          return data;
        });
  }

  Future<void> updatePresence(bool online) async {
    if (!available) return;
    try {
      await _db.collection('users').doc(uid).set({
        'online': online,
        'lastSeen': NovaField.serverTimestamp(),
      }, merge: true);
    } catch (_) {}
  }

  Future<void> setIgnored(String targetUid, bool value) async {
    if (targetUid.isEmpty) return;
    await _loadPrefs();
    value ? _ignored.add(targetUid) : _ignored.remove(targetUid);
    await _savePref(_ignoredKey, _ignored);
  }

  Future<void> setUnreadMark(String convId, bool value) =>
      _setMembership('unreadMarks', convId, value);

  Future<NChatFolder?> createFolder(
    String name, {
    String emoji = '',
    String color = 'teal',
    List<String> conversationIds = const [],
    List<String> excludedConversationIds = const [],
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    await _loadPrefs();
    final folder = NChatFolder(
      id: 'folder_${_conversations.doc().id}',
      name: clean,
      emoji: emoji,
      color: color,
      conversationIds: conversationIds,
      excludedConversationIds: excludedConversationIds,
    );
    _folders = [..._folders, folder];
    await _saveFolders();
    return folder;
  }

  Future<void> renameFolder(String folderId, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    await _loadPrefs();
    var changed = false;
    _folders = _folders.map((f) {
      if (f.id != folderId) return f;
      changed = true;
      return f.copyWith(name: clean);
    }).toList();
    if (changed) await _saveFolders();
  }

  Future<void> updateFolderMeta(
    String folderId, {
    String? name,
    String? emoji,
    String? color,
  }) async {
    await _loadPrefs();
    var changed = false;
    _folders = _folders.map((f) {
      if (f.id != folderId) return f;
      changed = true;
      return f.copyWith(
        name: name == null || name.trim().isEmpty ? null : name.trim(),
        emoji: emoji,
        color: color,
      );
    }).toList();
    if (changed) await _saveFolders();
  }

  Future<void> deleteFolder(String folderId) async {
    await _loadPrefs();
    final next = _folders.where((f) => f.id != folderId).toList();
    if (next.length == _folders.length) return;
    _folders = next;
    await _saveFolders();
  }

  Future<void> setFolderMembership(
    String folderId,
    String convId,
    bool value,
  ) async {
    if (convId.isEmpty) return;
    await _loadPrefs();
    var changed = false;
    _folders = _folders.map((f) {
      if (f.id != folderId) return f;
      final ids = f.conversationIds.toList();
      final excluded = f.excludedConversationIds.toList();
      final has = ids.contains(convId);
      if (value && !has) {
        ids.add(convId);
        excluded.remove(convId);
        changed = true;
      } else if (!value && has) {
        ids.remove(convId);
        changed = true;
      }
      return f.copyWith(
        conversationIds: ids,
        excludedConversationIds: excluded,
      );
    }).toList();
    if (changed) await _saveFolders();
  }

  Future<void> setFolderExclusion(
    String folderId,
    String convId,
    bool value,
  ) async {
    if (convId.isEmpty) return;
    await _loadPrefs();
    var changed = false;
    _folders = _folders.map((f) {
      if (f.id != folderId) return f;
      final excluded = f.excludedConversationIds.toList();
      final included = f.conversationIds.toList();
      final has = excluded.contains(convId);
      if (value && !has) {
        excluded.add(convId);
        included.remove(convId);
        changed = true;
      } else if (!value && has) {
        excluded.remove(convId);
        changed = true;
      }
      return f.copyWith(
        conversationIds: included,
        excludedConversationIds: excluded,
      );
    }).toList();
    if (changed) await _saveFolders();
  }

  List<String> foldersOf(String convId) {
    if (convId.isEmpty) return const [];
    return _folders
        .where((f) => f.conversationIds.contains(convId))
        .map((f) => f.id)
        .toList();
  }

  static const String _folderInviteChars =
      'abcdefghijklmnopqrstuvwxyz0123456789';

  String _randomFolderToken() {
    final rand = Random.secure();
    return List.generate(
      10,
      (_) => _folderInviteChars[rand.nextInt(_folderInviteChars.length)],
    ).join();
  }

  Future<List<Map<String, String>>> shareableFolderChats(
    String folderId,
  ) async {
    final folder = _folders.firstWhereOrNull((f) => f.id == folderId);
    if (folder == null || folder.conversationIds.isEmpty || !available) {
      return const [];
    }
    final out = <Map<String, String>>[];
    for (final id in folder.conversationIds) {
      final snap = await _conversations.doc(id).get();
      final data = snap.data();
      if (data == null) continue;
      final visibility = (data['visibility'] ?? '').toString();
      final slug = (data['publicSlug'] ?? '').toString();
      if (visibility != 'public' || slug.isEmpty) continue;
      out.add({
        'slug': slug,
        'name': (data['name'] ?? '').toString(),
        'kind': (data['kind'] ?? 'group').toString(),
      });
    }
    return out;
  }

  Future<String?> createFolderInviteLink(String folderId) async {
    if (!available || uid == null) return null;
    final folder = _folders.firstWhereOrNull((f) => f.id == folderId);
    if (folder == null) return null;
    final shareable = await shareableFolderChats(folderId);
    if (shareable.isEmpty) return null;
    final token = _randomFolderToken();
    await _db.collection('nchat_folder_invites').doc(token).set({
      'ownerId': uid,
      'folderName': folder.name,
      'folderEmoji': folder.emoji,
      'folderColor': folder.color,
      'chats': shareable,
      'createdAt': NovaField.serverTimestamp(),
    });
    return 'n.chat/folder/$token';
  }

  Future<Map<String, dynamic>?> resolveFolderInvite(String tokenOrLink) async {
    if (!available) return null;
    final token = tokenOrLink.trim().split('/').last;
    if (token.isEmpty) return null;
    final snap = await _db.collection('nchat_folder_invites').doc(token).get();
    if (!snap.exists) return null;
    return snap.data();
  }

  Future<int> importFolderInvite(
    String tokenOrLink,
    List<Map<String, String>> chats,
    String folderName,
  ) async {
    var joined = 0;
    await _loadPrefs();
    final ids = <String>[];
    for (final chat in chats) {
      final slug = chat['slug'] ?? '';
      if (slug.isEmpty) continue;
      final conv = await resolvePublicCommunity(slug);
      if (conv == null) continue;
      if (!conv.participants.contains(uid)) {
        if (conv.verification || conv.rules.isNotEmpty) continue;
        final result = await SpaceService.call('join', id: conv.id);
        if (result['status'] != 'joined') continue;
      }
      ids.add(conv.id);
      joined += 1;
    }
    if (ids.isEmpty) return 0;
    _folders = [
      ..._folders,
      NChatFolder(
        id: 'folder_${_conversations.doc().id}',
        name: folderName,
        conversationIds: ids,
      ),
    ];
    await _saveFolders();
    return joined;
  }

  Future<void> setWallpaper(String convId, String wallpaperId) async {
    final me = uid;
    if (convId.isEmpty) return;
    await _loadPrefs();
    if (uid != me) return;
    await _saveSettings({
      'wallpaper': wallpaperId.trim().isEmpty ? null : wallpaperId.trim(),
    }, room: convId);
  }

  String wallpaperOf(String convId) =>
      _settings.text('wallpaper', room: convId);

  Future<void> setDraft(String convId, String text, {String? replacing}) async {
    final owner = uid;
    if (convId.isEmpty || owner == null) return;
    await _loadPrefs();
    if (owner != uid) return;
    if (replacing != null && draftOf(convId) != replacing) return;
    final next = text.trim().isEmpty ? '' : text;
    if (draftOf(convId) == next && !_dirtyDrafts.contains(convId)) return;
    if (next.isEmpty) {
      _drafts.remove(convId);
    } else {
      _drafts[convId] = next;
    }
    _draftChanged.add(convId);
    _dirtyDrafts.add(convId);
    await _saveMapPref(_draftsKey, _drafts);
    if (owner == uid && draftOf(convId) == next) _dirtyDrafts.remove(convId);
  }

  String draftOf(String convId) =>
      _loadedPrefsUid == uid ? _drafts[convId] ?? '' : '';

  void _rememberPeerName(String peerUid, String name) {
    final clean = name.trim();
    if (peerUid.isEmpty || clean.isEmpty) return;
    _peerNames[peerUid] = clean;
  }

  Future<void> _savePeerNames() async {
    if (_peerNames.isEmpty) return;
    try {
      await _saveMapPref(_peerNamesKey, _peerNames);
    } catch (err) {
      Logs.messages.log("savePeerNames failed: $err");
    }
  }

  Future<void> sendVoice(String convId, String url, int durationSeconds) async {
    await _sendMessage(convId, {
      'type': 'audio',
      'subtype': 'voice',
      'mediaUrl': url,
      'duration': max(0, durationSeconds),
    });
  }

  Future<String> sendFile(
    String convId,
    String url,
    String fileName,
    int fileSize, {
    String clientMessageId = '',
    ChatMessage? replyTo,
    String replySenderName = '',
  }) => _sendMessage(convId, {
    'type': 'file',
    'mediaUrl': url,
    'fileName': fileName.trim(),
    'fileSize': max(0, fileSize),
    if (replyTo != null) ...{
      'replyToId': replyTo.id,
      if (replyTo.expiresAt == null)
        'replyPreview': String.fromCharCodes(replyTo.preview.runes.take(2000)),
      'replySenderName': String.fromCharCodes(replySenderName.runes.take(80)),
    },
  }, clientMessageId: clientMessageId);

  Future<void> sendLocation(String convId, NChatLocationData location) async {
    if (!location.isValid) throw ArgumentError('Invalid location');
    await _sendMessage(convId, {
      'type': 'text',
      'subtype': NChatAttachSubtype.location,
      'location': location.toMap(),
      'text': location.name.trim().isNotEmpty
          ? location.name.trim()
          : location.coordinateLabel,
    });
  }

  Future<void> sendPoll(String convId, NChatPollData poll) async {
    await _sendMessage(convId, {
      'type': 'text',
      'text': poll.question,
      'subtype': NChatAttachSubtype.poll,
      'poll': poll.toMap(),
    });
  }

  Future<void> sendChecklist(String convId, NChatChecklistData list) async {
    await _sendMessage(convId, {
      'type': 'text',
      'text': list.title,
      'subtype': NChatAttachSubtype.checklist,
      'checklist': list.toMap(),
    });
  }

  Future<void> sendShare(
    String convId,
    NChatShareData share, {
    String caption = '',
  }) async {
    await _sendMessage(convId, {
      'type': 'text',
      'text': caption,
      'subtype': NChatAttachSubtype.share,
      'share': share.toMap(),
    });
  }

  Future<void> votePoll(String convId, String msgId, int index) async {
    await SpaceService.message('vote', convId, {
      'msgId': msgId,
      'index': index,
    });
  }

  Future<void> closePoll(String convId, String msgId) async {
    await SpaceService.message('close', convId, {'msgId': msgId});
  }

  Future<void> toggleChecklistTask(
    String convId,
    String msgId,
    String taskId,
  ) async {
    await SpaceService.message('task', convId, {
      'msgId': msgId,
      'taskId': taskId,
    });
  }

  Future<void> sendCallEvent(
    String convId, {
    required bool video,
    required String status,
    int durationSeconds = 0,
    String callId = '',
  }) async {
    await _sendMessage(convId, {
      'type': 'text',
      'subtype': 'event',
      'eventKind': status == 'answered'
          ? NChatEventKind.callOutgoing.name
          : NChatEventKind.callMissed.name,
      'callType': video ? 'video' : 'voice',
      'callStatus': status,
      'duration': durationSeconds,
      'callId': callId,
    });
  }

  String newForwardBatchId() => _conversations.doc().id;

  Future<void> forwardMessage(
    String targetConvId,
    ChatMessage message, {
    required String sourceConversationId,
    required String batchId,
    required String owner,
    bool hideSender = false,
    bool hideCaption = false,
    String caption = '',
  }) {
    if (uid != owner ||
        message.id.isEmpty ||
        message.deleted ||
        message.isHiddenFor(owner) ||
        message.expiresAt != null ||
        nchatSubtypeOf(message) == NChatSubtype.event) {
      throw ChatAccessDenied(targetConvId);
    }
    final operation = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              owner,
              batchId,
              sourceConversationId,
              message.id,
              targetConvId,
            ]),
          ),
        )
        .toString();
    final active = _forwardInFlight[operation];
    if (active != null) return active;
    final pending =
        SpaceService.message('send', targetConvId, {
              'clientMessageId': operation,
              'forward': {
                'conversationId': sourceConversationId,
                'messageId': message.id,
                if (message.extras['albumId'] is String) 'batchId': batchId,
                'hideSender': hideSender,
                'hideCaption': hideCaption,
                if (caption.isNotEmpty) 'caption': caption,
              },
            })
            .then<void>((result) {
              if (result['id'] is! String)
                throw const FormatException('message_id');
            })
            .whenComplete(() {
              _forwardInFlight.remove(operation);
            });
    _forwardInFlight[operation] = pending;
    return pending;
  }

  Future<List<Map<String, String>>> contacts({int limit = 30}) async {
    final owner = uid;
    if (!available || owner == null) return [];
    await _loadPrefs();
    if (uid != owner) return [];
    final snap = await _conversations
        .where('participants', arrayContains: owner)
        .get(serverOnly: true);
    if (uid != owner) return [];
    final convs = snap.docs.map((d) => Conversation.fromMap(d.data(), d.id)).toList()
      ..sort((a, b) => (b.lastMessageAt ?? DateTime(0)).compareTo(a.lastMessageAt ?? DateTime(0)));
    final peers = <String>{};
    for (final conv in convs) {
      if (conv.kind != 'direct' || conv.isHiddenFor(owner)) continue;
      final other = conv.otherParticipant(owner);
      if (other.isEmpty || other == owner) continue;
      if (_blocked.contains(other) || _ignored.contains(other)) continue;
      peers.add(other);
      if (peers.length >= limit) break;
    }
    if (peers.isEmpty) return [];
    final out = await memberInfos(peers.toList(), throwOnError: true);
    if (uid != owner) return [];
    for (final card in out) {
      _rememberPeerName(card['uid']!, card['nickname'] ?? '');
    }
    await _savePeerNames();
    return out;
  }

  Future<List<Conversation>> searchConversations(String query) async {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return [];
    try {
      await _loadPrefs();
      final convs = await cachedConversations();
      final matches =
          convs.where((conv) {
            if (conv.isHiddenFor(uid ?? '')) return false;
            final isDirect = conv.kind == 'direct';
            if (isDirect) {
              final other = conv.otherParticipant(uid ?? '');
              if (_blocked.contains(other)) return false;
              final name = (_peerNames[other] ?? '').toLowerCase();
              if (name.isNotEmpty && name.contains(q)) return true;
              return other.toLowerCase().contains(q);
            }
            if (conv.name.toLowerCase().contains(q)) return true;
            if (conv.description.toLowerCase().contains(q)) return true;
            if (conv.publicSlug.toLowerCase().contains(q)) return true;
            return conv.lastMessage.toLowerCase().contains(q);
          }).toList()..sort(
            (a, b) => (b.lastMessageAt ?? DateTime(0)).compareTo(
              a.lastMessageAt ?? DateTime(0),
            ),
          );
      return matches;
    } catch (err) {
      Logs.messages.log("searchConversations failed: $err");
      return [];
    }
  }

  Future<List<Conversation>> discoverPublicChats(String query) async {
    if (!available) return [];
    final raw = query.trim();
    if (raw.isEmpty) return [];
    final upper = '$raw';
    try {
      final results = await Future.wait([
        _db
            .collection('nchat_directory')
            .where('visibility', isEqualTo: 'public')
            .where('name', isGreaterThanOrEqualTo: raw)
            .where('name', isLessThan: upper)
            .limit(20)
            .get(),
        _db
            .collection('nchat_directory')
            .where('visibility', isEqualTo: 'public')
            .where('publicSlug', isGreaterThanOrEqualTo: raw.toLowerCase())
            .where('publicSlug', isLessThan: '${raw.toLowerCase()}')
            .limit(20)
            .get(),
      ]);
      final me = uid ?? '';
      final seen = <String>{};
      final found = <Conversation>[];
      for (final snap in results) {
        for (final doc in snap.docs) {
          if (!seen.add(doc.id)) continue;
          final conv = Conversation.fromMap(doc.data(), doc.id);
          if (conv.participants.contains(me)) continue;
          found.add(conv);
        }
      }
      found.sort((a, b) => b.subscriberCount.compareTo(a.subscriberCount));
      return found;
    } catch (err) {
      Logs.messages.log('discoverPublicChats failed: $err');
      return [];
    }
  }
}
