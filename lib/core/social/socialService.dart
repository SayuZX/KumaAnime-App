import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException, novaMemberCall;
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart'
    show DecorationSlot, activeDecorationId;

class SocialComment {
  final String id;
  final String uid;
  final String nickname;
  final String avatar;
  final String text;
  final DateTime? createdAt;

  SocialComment({
    required this.id,
    required this.uid,
    required this.nickname,
    required this.avatar,
    required this.text,
    this.createdAt,
  });

  factory SocialComment.fromDoc(NovaRow doc) {
    final data = doc.data();
    return SocialComment(
      id: doc.id,
      uid: (data['uid'] ?? '').toString(),
      nickname: (data['nickname'] ?? 'Anon').toString(),
      avatar: (data['avatar'] ?? '').toString(),
      text: (data['text'] ?? '').toString(),
      createdAt: (data['createdAt'] as Timestamp?)?.toDate(),
    );
  }

  factory SocialComment.fromMap(Map<String, dynamic> data, String id) {
    return SocialComment(
      id: id,
      uid: (data['uid'] ?? '').toString(),
      nickname: (data['nickname'] ?? 'Anon').toString(),
      avatar: (data['avatar'] ?? '').toString(),
      text: (data['text'] ?? '').toString(),
      createdAt: data['createdAt'] != null
          ? DateTime.tryParse(data['createdAt'].toString())
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'nickname': nickname,
      'avatar': avatar,
      'text': text,
      'createdAt': createdAt?.toIso8601String(),
    };
  }
}

enum LeaderboardMetric { activity, seniority }

class LeaderboardEntry {
  final String uid;
  final String nickname;
  final String username;
  final String avatar;
  final String badge;
  final String role;
  final bool verified;
  final int level;
  final String clanTag;
  final int episodesWatched;
  final DateTime? createdAt;
  final bool isCurrentUser;

  LeaderboardEntry({
    required this.uid,
    required this.nickname,
    this.username = '',
    required this.avatar,
    this.badge = '',
    this.role = '',
    this.verified = false,
    this.level = 0,
    this.clanTag = '',
    required this.episodesWatched,
    required this.createdAt,
    required this.isCurrentUser,
  });
}

class ProfileConnection {
  final String type;
  final String label;
  final bool verified;
  final String url;

  ProfileConnection({
    required this.type,
    required this.label,
    this.verified = false,
    this.url = '',
  });

  factory ProfileConnection.fromMap(Map<dynamic, dynamic> map) =>
      ProfileConnection(
        type: (map['type'] ?? map['platform'] ?? '').toString(),
        label: (map['label'] ?? map['handle'] ?? '').toString(),
        verified: map['verified'] == true,
        url: (map['url'] ?? '').toString(),
      );

  Map<String, dynamic> toMap() => {
    'type': type,
    'label': label,
    'verified': verified,
    'url': url,
  };
}

enum FriendAction { send, accept, decline, cancel, remove, block, unblock }

enum FriendDiscovery { search, suggest, mutual }

class FriendEntry {
  const FriendEntry({
    required this.uid,
    this.nickname = '',
    this.avatar = '',
    this.username = '',
    this.status = '',
    this.knownBy = '',
    this.since,
  });

  final String uid;
  final String nickname;
  final String avatar;
  final String username;
  final String status;
  final String knownBy;
  final DateTime? since;

  factory FriendEntry.fromMap(String uid, Map data) => FriendEntry(
    uid: uid,
    nickname: UserRead.nameOf(data, uid),
    avatar: UserRead.avatarOf(data),
    username: UserRead.str(data, UserFields.username),
    status: UserRead.str(data, 'status'),
    knownBy: UserRead.str(data, 'knownBy'),
    since: data['since'] is Timestamp
        ? (data['since'] as Timestamp).toDate()
        : null,
  );
}

typedef FriendPage = ({List<FriendEntry> items, Map<String, dynamic>? next});
typedef FriendWindow = ({List<FriendEntry> items, bool cached});

class _MountedProfile extends ValueNotifier<UserProfile?> {
  _MountedProfile(this.uid, super.value);

  final String uid;

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) SocialService.instance._publicProfiles.remove(uid);
  }
}

enum ProfileSaveFailure implements Exception { conflict, usernameTaken, locked }

class SocialService {
  SocialService._() {
    profileNotifier.addListener(() {
      final currentUid = _uid;
      if (currentUid != null) {
        _profileCache.remove(currentUid);
        _publicProfiles[currentUid]?.value = profileNotifier.value;
      }
      _syncActivity();
    });
  }

  static final SocialService instance = SocialService._();

  static const String _nicknameKey = 'socialNickname';
  static const String _avatarKey = 'socialAvatar';
  static const String _localUidKey = 'socialLocalUid';
  static const String _profileKey = 'socialProfile';
  static const String _pendingSyncKey = 'socialProfilePendingSync';

  int _identityRevision = 0;
  bool _anonymous = true;
  bool _ready = false;
  bool _useNova = false;
  bool _pendingProfile = false;
  bool _accountLive = false;
  Object? _accountError;
  Timestamp? _profileUpdatedAt;
  String? _uid;
  UserProfile _profile = UserProfile();
  DateTime? _createdAt;
  DateTime? _usernameChangedAt;
  int _episodesWatched = 0;
  Set<String> _grantedBadges = {};
  StreamSubscription<NovaSnapshot>? _userSub;
  String _subscriberRole = '';
  DateTime? _subscriptionActiveUntil;
  bool _subscriptionLifetime = false;
  Set<String> _subscriptionBadgeIds = {};
  List<ProfileConnection> _connections = [];
  Set<String> _ownedCosmetics = {};

  final profileNotifier = ValueNotifier<UserProfile>(UserProfile());
  Map<String, dynamic> _account = const {};
  Map<String, dynamic> get accountDocument => {
    ..._profile.toMap(),
    for (final key in const [
      'roles',
      'verified',
      'createdAt',
      'episodesWatched',
      'level',
      'xp',
      'clanId',
      'clanTag',
      'clanRole',
      'online',
      'onlineUntil',
      'lastSeen',
      'nchatPrefs',
      'connections',
      'liveActivity',
      'subscriberRole',
      'subscriptionBadgeIds',
      'subscriptionLifetime',
      'subscriptionActiveUntil',
      'socialRevision',
      'nchatJoinedAt',
      'joinedAt',
    ])
      if (_account.containsKey(key)) key: _account[key],
  };
  final _activity = <String, String>{};
  final _published = <String, String>{};
  Timer? _heartbeat;
  Future<void> _publishing = Future.value();

  void setActivity(String kind, String? title) {
    if (!_ready || !_useNova || _anonymous) return;
    if (title == null || title.trim().isEmpty) {
      if (_activity.remove(kind) == null) return;
    } else {
      if (_activity[kind] == title) return;
      _activity[kind] = title;
    }
    _syncActivity();
  }

  void _syncActivity({bool renew = false}) {
    if (!_ready || !_useNova || _anonymous || _uid == null) return;
    if (_activity.isEmpty && _published.isEmpty && _heartbeat == null) return;
    final revision = _identityRevision;
    final owner = _uid!;
    final active = _profile.shareActivity
        ? _activity
        : const <String, String>{};
    if (active.isEmpty) {
      _heartbeat?.cancel();
      _heartbeat = null;
    } else {
      _heartbeat ??= Timer.periodic(
        const Duration(minutes: 1),
        (_) => _syncActivity(renew: true),
      );
    }
    if (_published.isEmpty && active.isEmpty) return;
    for (final kind in {...active.keys, ..._published.keys}) {
      final title = active[kind];
      if (!renew && _published[kind] == title) continue;
      if (title == null) {
        _published.remove(kind);
      } else {
        _published[kind] = title;
      }
      _publishing = _publishing.then((_) async {
        if (revision != _identityRevision || _published[kind] != title) return;
        try {
          await callAsMember(owner, 'socialProfile', {
            'uid': owner,
            'action': 'activity',
            'kind': kind,
            'title': title == null
                ? ''
                : String.fromCharCodes(title.runes.take(256)),
          });
        } on Exception catch (error) {
          Logs.app.log('[SOCIAL] activity unavailable: ${error.runtimeType}');
        }
      });
    }
  }

  final _publicProfiles = <String, _MountedProfile>{};
  final _profileCache = <String, ({UserProfile profile, DateTime loaded})>{};
  final _profilesLoading = <String>{};

  static bool validProfileUid(String id) =>
      id.isNotEmpty && id.trim() == id && !id.contains('/');

  void _cacheProfile(String uid, UserProfile profile, DateTime loaded) {
    _profileCache.remove(uid);
    if (_profileCache.length >= 256) {
      _profileCache.remove(_profileCache.keys.first);
    }
    _profileCache[uid] = (profile: profile, loaded: loaded);
  }

  /// Shared memory only. Lists/services hydrate once, never an avatar build.
  ValueListenable<UserProfile?> cachedProfileListenable(String targetUid) {
    return _publicProfiles.putIfAbsent(
      targetUid,
      () => _MountedProfile(
        targetUid,
        targetUid == _uid
            ? profileNotifier.value
            : _profileCache[targetUid]?.profile,
      ),
    );
  }

  UserProfile? rememberUserProfile(
    String targetUid,
    Map<dynamic, dynamic> data,
  ) {
    if (!validProfileUid(targetUid) || data.isEmpty) return null;
    if (targetUid == _uid) return profileNotifier.value;
    final profile = UserProfile.fromMap(data);
    _cacheProfile(targetUid, profile, DateTime.now());
    final mounted = _publicProfiles[targetUid];
    final previous = mounted?.value;
    if (mounted != null && (previous == null ||
        previous.avatar != profile.avatar ||
        previous.banner != profile.banner ||
        previous.bannerSeed != profile.bannerSeed ||
        previous.avatarDecorationId != profile.avatarDecorationId ||
        previous.avatarFrameId != profile.avatarFrameId ||
        previous.resolvedName != profile.resolvedName)) {
      mounted.value = profile;
    }
    return profile;
  }

  void redactUserProfile(String targetUid) {
    if (targetUid == _uid) return;
    // An empty profile explicitly suppresses stored sender photos; null
    // means the avatar has no projection and may use its caller's fallback.
    final redacted = UserProfile();
    _cacheProfile(targetUid, redacted, DateTime.now());
    _publicProfiles[targetUid]?.value = redacted;
  }

  Future<void> hydrateUserProfiles(Iterable<String> userIds) async {
    if (!_useNova) return;
    final now = DateTime.now();
    final revision = _identityRevision;
    final missing = userIds.toSet().where((id) {
      if (!validProfileUid(id) || id == _uid || _profilesLoading.contains(id)) {
        return false;
      }
      final loaded = _profileCache[id]?.loaded;
      return loaded == null ||
          now.difference(loaded) > const Duration(minutes: 5);
    }).toList();
    _profilesLoading.addAll(missing);
    try {
      for (var start = 0; start < missing.length; start += 10) {
        if (revision != _identityRevision) return;
        final end = start + 10 < missing.length ? start + 10 : missing.length;
        final ids = missing.sublist(start, end);
        final snapshot = await _db
            .collection('users')
            .where(NovaField.documentId, whereIn: ids)
            .get();
        if (revision != _identityRevision) return;
        for (final doc in snapshot.docs) {
          final loaded = _profileCache[doc.id]?.loaded;
          if (loaded == null || loaded.isBefore(now))
            rememberUserProfile(doc.id, doc.data());
        }
        for (final id in ids) {
          if (_profileCache[id]?.loaded.isBefore(now) ?? true) {
            redactUserProfile(id);
          }
        }
      }
    } catch (error) {
      Logs.app.log('[SOCIAL] public profile hydration failed: $error');
    } finally {
      if (revision == _identityRevision) _profilesLoading.removeAll(missing);
    }
  }

  final Map<String, StreamController<List<SocialComment>>> _commentControllers =
      {};
  final Map<String, StreamController<Map<String, int>>> _countsControllers = {};

  bool get isReady => _ready;
  bool get isOnline => _useNova;
  bool get accountSynced => _accountLive && !_pendingProfile;
  Object? get accountError => _accountError;
  Object? get socialRevision => _account['socialRevision'];
  String? get uid => _uid;
  UserProfile get profile => _profile;
  String get nickname => _profile.resolvedName.isNotEmpty
      ? _profile.resolvedName
      : _defaultNickname();
  String get avatar => _profile.avatarUrl;
  String get googlePhotoUrl => UserRead.str(_account, 'googlePhotoUrl');
  String get username => _profile.username;
  DateTime? get accountCreatedAt => _createdAt;
  DateTime? get usernameChangedAt => _usernameChangedAt;
  Duration get usernameCooldownLeft =>
      UsernamePolicy.cooldownRemaining(_usernameChangedAt);
  int get usernameCooldownDaysLeft =>
      UsernamePolicy.cooldownDaysLeft(_usernameChangedAt);
  bool get canChangeUsername => usernameCooldownLeft == Duration.zero;
  int get episodesWatched => _episodesWatched;
  Set<String> get grantedBadges => _grantedBadges;
  bool get hasActiveSubscription =>
      _useNova &&
      !_anonymous &&
      (_subscriptionLifetime ||
          (_subscriptionActiveUntil?.isAfter(DateTime.now()) ?? false));
  String get subscriberRole => hasActiveSubscription ? _subscriberRole : '';
  Set<String> get subscriptionBadgeIds => hasActiveSubscription
      ? Set.unmodifiable(_subscriptionBadgeIds)
      : const {};
  List<ProfileConnection> get connections => List.unmodifiable(_connections);
  Set<String> get ownedCosmetics => Set.unmodifiable(_ownedCosmetics);
  bool ownsCosmetic(String id) => _ownedCosmetics.contains(id);
  int get accountAgeDays =>
      _createdAt == null ? 0 : DateTime.now().difference(_createdAt!).inDays;

  NovaStore get _db => NovaStore.instance;

  String _defaultNickname() {
    final u = _uid ?? '0000';
    return "Otaku-${u.substring(0, u.length < 4 ? u.length : 4)}";
  }

  Future<void> init() async {
    final revision = ++_identityRevision;
    final previous = _userSub;
    _userSub = null;
    final user =
        FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile
        ? FirebaseAuth.instance.currentUser
        : null;
    _profilesLoading.clear();
    _account = const {};
    _activity.clear();
    _published.clear();
    _heartbeat?.cancel();
    _heartbeat = null;
    if (_uid != user?.uid || _anonymous != user?.isAnonymous) {
      _profileCache.clear();
      for (final profile in _publicProfiles.values.toList(growable: false)) {
        profile.value = null;
      }
    }
    _ready = false;
    _useNova = user != null;
    _pendingProfile = false;
    _accountLive = false;
    _accountError = null;
    _profileUpdatedAt = null;
    _uid = user?.uid;
    _anonymous = user?.isAnonymous ?? true;
    _subscriberRole = '';
    _subscriptionActiveUntil = null;
    _subscriptionLifetime = false;
    _subscriptionBadgeIds = {};
    _ownedCosmetics = {};
    _grantedBadges = {};
    _connections = [];
    _episodesWatched = 0;
    _createdAt = _usernameChangedAt = null;
    _profile = UserProfile();
    profileNotifier.value = _profile.copy();
    await previous?.cancel();
    if (revision != _identityRevision) return;
    try {
      if (user != null) {
        await _loadProfile(revision, user.uid);
        if (revision != _identityRevision) return;
        _userSub = _db
            .collection('users')
            .doc(user.uid)
            .snapshots()
            .listen(
              (snap) {
                if (revision != _identityRevision ||
                    FirebaseAuth.instance.currentUser?.uid != user.uid) {
                  return;
                }
                if (snap.fromCache) {
                  _accountLive = false;
                  profileNotifier.value = _profile.copy();
                  return;
                }
                final data = snap.data();
                if (data == null) {
                  _accountLive = false;
                  _accountError = FirebaseException(plugin: 'nova_store', code: 'not-found');
                  _applyAccount(const {});
                  profileNotifier.value = _profile.copy();
                  return;
                }
                _accountLive = true;
                _accountError = null;
                final updated = data[UserFields.updatedAt];
                if (updated is Timestamp && _profileUpdatedAt != null &&
                    updated.compareTo(_profileUpdatedAt!) < 0) return;
                final changed = updated != _profileUpdatedAt;
                _applyAccount(data);
                if (changed && !_pendingProfile) {
                  unawaited(_cacheAccount(revision, user.uid));
                }
                profileNotifier.value = _profile.copy();
              },
              onError: (Object err) {
                if (revision != _identityRevision) return;
                _accountLive = false;
                _accountError = err;
                if (err is FirebaseException &&
                    const {'permission-denied', 'unauthenticated'}.contains(err.code)) {
                  _applyAccount(const {});
                }
                profileNotifier.value = _profile.copy();
                Logs.app.log('[SOCIAL] subscriber stream failed: ${err.runtimeType}');
              },
            );
      } else {
        await _loadLocalProfile(revision);
      }
    } catch (err) {
      if (revision != _identityRevision) return;
      _accountError = err;
      Logs.app.log('[SOCIAL] account initialization failed: ${err.runtimeType}');
    } finally {
      if (revision == _identityRevision) {
        _ready = true;
        profileNotifier.value = _profile.copy();
      }
    }
  }

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> _loadLocalProfile(int revision) async {
    final box = await _box();
    var storedUid = box.get(_localUidKey) as String?;
    if (storedUid == null || storedUid.isEmpty) {
      storedUid = "local_${DateTime.now().millisecondsSinceEpoch}";
      await box.put(_localUidKey, storedUid);
    }
    if (revision != _identityRevision) return;
    _uid = storedUid;
    _profile = _readLocalProfile(box);
    profileNotifier.value = _profile.copy();
    _createdAt ??= DateTime.now();
  }

  UserProfile _readLocalProfile(Box box) {
    final stored = box.get(_profileKey);
    if (stored is Map) return UserProfile.fromMap(stored);
    final name = (box.get(_nicknameKey) as String?) ?? "";
    return UserProfile(
      displayName: name,
      nickname: name,
      avatarUrl: (box.get(_avatarKey) as String?) ?? "",
    );
  }

  Future<void> _writeLocalProfile(Box box, UserProfile p, String? owner) {
    if (owner != null) return box.put('$_profileKey:$owner', p.toMap());
    return box.putAll({
      _profileKey: p.toMap(),
      _nicknameKey: p.nickname,
      _avatarKey: p.avatar,
    });
  }

  void _applyAccount(Map<String, dynamic> data) {
    _account = data;
    final updated = data[UserFields.updatedAt];
    _profileUpdatedAt = updated is Timestamp ? updated : null;
    _profile = UserProfile.fromMap(data);
    _createdAt = profileDate(data[UserFields.createdAt]) ??
        FirebaseAuth.instance.currentUser?.metadata.creationTime;
    _usernameChangedAt = profileDate(data[UserFields.usernameChangedAt]);
    _episodesWatched = UserRead.integer(data, 'episodesWatched');
    _subscriberRole = UserRead.str(data, 'subscriberRole');
    _subscriptionActiveUntil = profileDate(data['subscriptionActiveUntil']);
    _subscriptionLifetime = data['subscriptionLifetime'] == true;
    _subscriptionBadgeIds = UserRead.strList(data, [
      'subscriptionBadgeIds',
    ]).toSet();
    _ownedCosmetics = UserRead.strList(data, ['ownedCosmetics']).toSet();
    _grantedBadges = UserRead.strList(data, [UserFields.badges]).toSet();
    _connections =
        (data['connections'] as List?)
            ?.whereType<Map>()
            .map(ProfileConnection.fromMap)
            .toList() ??
        [];
  }

  Future<void> _cacheAccount(int revision, String owner) async {
    try {
      final box = await _box();
      if (revision != _identityRevision || _pendingProfile) return;
      await _writeLocalProfile(box, _profile, owner);
    } on HiveError catch (error) {
      Logs.app.log('[SOCIAL] profile cache failed: ${error.runtimeType}');
    }
  }

  Future<void> _loadProfile(int revision, String uid) async {
    try {
      final box = await _box();
      if (revision != _identityRevision) return;
      final cached = box.get('$_profileKey:$uid');
      if (cached is Map) _profile = UserProfile.fromMap(cached);
      final pendingKey = '$_pendingSyncKey:$uid';
      final pendingSync = cached is Map && box.get(pendingKey) == true;
      _pendingProfile = pendingSync;

      if (_useNova && _uid == uid) {
        final ref = _db.collection('users').doc(uid);

        if (pendingSync) {
          try {
            final edits = _profile.toEditableMap();
            for (final key in [
              UserFields.showStatus,
              UserFields.showSocialLinks,
              UserFields.shareActivity,
              UserFields.socialLinks,
              UserFields.bannerSeed,
            ]) {
              if (!cached.containsKey(key)) edits.remove(key);
            }
            if (!cached.containsKey(UserFields.profileEffect)) edits.remove(UserFields.profileEffect);
            await ref.set({
              ...edits,
              UserFields.updatedAt: NovaField.serverTimestamp(),
            }, merge: true);
            await box.put(pendingKey, false);
            if (revision != _identityRevision) return;
            _pendingProfile = false;
            Logs.app.log('[SOCIAL] pushed pending profile changes');
          } catch (err) {
            Logs.app.log('[SOCIAL] pending sync failed: $err');
          }
        }

        final snap = await ref.get();
        if (revision != _identityRevision) return;
        final data = snap.data();
        if (data != null) {
          _applyAccount(data);
          if (!_pendingProfile) {
            await _writeLocalProfile(box, _profile, uid);
            if (revision != _identityRevision) return;
          }
        }

        _createdAt ??= FirebaseAuth.instance.currentUser?.metadata.creationTime;
      }
    } catch (err) {
      if (revision != _identityRevision) return;
      _accountError = err;
      Logs.app.log('[SOCIAL] profile load failed: ${err.runtimeType}');
    }
  }

  Stream<int> watchOrbBalance() {
    final owner = memberUid;
    if (owner == null) return const Stream.empty();
    return _db.doc('orb_wallets/$owner').snapshots(serverOnly: true)
        .where((_) => owner == memberUid)
        .map((snapshot) {
          if (!snapshot.exists) return 0;
          final balance = snapshot.data()?['balance'];
          if (balance is! int || balance < 0) {
            throw const FormatException('invalid_response');
          }
          return balance;
        })
        .distinct();
  }

  Future<UserProfile> profileForEditing() async {
    final owner = _uid;
    if (!_useNova || owner == null) return _profile.copy();
    final revision = _identityRevision;
    final user = _db.doc('users/$owner');
    if (_account.isEmpty) {
      final snapshot = await user.get(serverOnly: true);
      if (revision != _identityRevision) throw StateError('account_changed');
      if (!snapshot.exists) throw const FormatException('profile_missing');
      if (_account.isEmpty) {
        _applyAccount(snapshot.data()!);
        profileNotifier.value = _profile.copy();
      }
    }
    final draft = _profile.copy();
    if (!draft.showStatus || !draft.showSocialLinks) {
      final snap = await user.collection('private').doc('profile').get(serverOnly: true);
      if (revision != _identityRevision) throw StateError('account_changed');
      draft.restorePrivate(snap.data() ?? const {});
    }
    return draft;
  }

  Future<bool> saveUserProfile(
    UserProfile updated, {
    bool usernameChanged = false,
    UserProfile? original,
    Map<DecorationSlot, ({String before, String after})> selections = const {},
    Set<ProfileConnection> removedConnections = const {},
    ValueChanged<Exception>? onFailure,
  }) async {
    final revision = _identityRevision;
    final owner = _useNova ? _uid : null;
    if (!_ready || _uid == null || _useNova && owner != _db.currentUid) {
      onFailure?.call(const FormatException('account_changed'));
      return false;
    }
    final base = original ?? _profile;
    final next = updated.copy();
    if (updated.nickname != base.nickname &&
        updated.displayName == base.displayName) {
      next.displayName = updated.nickname;
    } else if (updated.displayName != base.displayName) {
      next.nickname = updated.displayName;
    }
    final patch = next.publicChangesSince(base);
    final privatePatch = next.privateChangesSince(base);
    if (owner == null) {
      if (selections.isNotEmpty || removedConnections.isNotEmpty) return false;
      final box = await _box();
      if (revision != _identityRevision) return false;
      await _writeLocalProfile(box, next, null);
      if (revision != _identityRevision) return false;
      _profile = next;
      profileNotifier.value = next.copy();
      return true;
    }
    final rename = patch.containsKey(UserFields.username);
    if (rename &&
        (!usernameChanged ||
            !UsernamePolicy.validateFormat(next.username).ok ||
            next.username != UsernamePolicy.normalize(next.username) ||
            (base.username.isNotEmpty && !canChangeUsername)))
      return false;
    if (patch.isEmpty &&
        privatePatch.isEmpty &&
        selections.isEmpty &&
        removedConnections.isEmpty)
      return true;

    final ref = _db.collection('users').doc(owner);
    try {
      final saved = await _db.runTransaction((tx) async {
        final current = (await tx.get(ref)).data();
        if (current == null || revision != _identityRevision) {
          throw StateError('account_changed');
        }
        final remote = UserProfile.fromMap(current);
        if (selections.isNotEmpty) {
          final snapshot = await tx.get(
            _db.collection('avatar_decorations').doc(owner),
          );
          final slots = snapshot.data();
          for (final entry in selections.entries) {
            final (key, expiry) = switch (entry.key) {
              DecorationSlot.avatar => ('id', 'validUntil'),
              DecorationSlot.effect => ('effectId', 'effectValidUntil'),
              DecorationSlot.nameplate => (
                'nameplateId',
                'nameplateValidUntil',
              ),
            };
            final until = slots?[expiry] as Timestamp?;
            final previous =
                slots == null &&
                    entry.key == DecorationSlot.avatar &&
                    remote.avatarDecorationId == 'wraith'
                ? 'wraith'
                : until != null && !until.toDate().isAfter(DateTime.now())
                ? 'none'
                : activeDecorationId(slots?[key] as String? ?? 'none');
            if (previous != entry.value.before &&
                previous != entry.value.after) {
              throw StateError('cosmetic_changed');
            }
          }
        }
        final conflict = remote.publicChangesSince(base);
        if (patch.keys.any(conflict.containsKey))
          throw StateError('profile_changed');
        if (privatePatch.isNotEmpty) {
          final private = await tx.get(
            ref.collection('private').doc('profile'),
          );
          remote.restorePrivate(private.data() ?? const {});
          if (privatePatch.keys.any(
            remote.privateChangesSince(base).containsKey,
          )) {
            throw StateError('private_profile_changed');
          }
        }
        final changesStatus =
            patch.containsKey(UserFields.customStatus) ||
            privatePatch.containsKey(UserFields.customStatus);
        final changesLinks =
            patch.containsKey(UserFields.socialLinks) ||
            privatePatch.containsKey(UserFields.socialLinks);
        if ((changesStatus &&
                UserRead.flag(current, UserFields.showStatus, true) !=
                    base.showStatus) ||
            (changesLinks &&
                UserRead.flag(current, UserFields.showSocialLinks, true) !=
                    base.showSocialLinks)) {
          throw StateError('privacy_changed');
        }
        if (rename) {
          final previous = UsernamePolicy.normalize(
            UserRead.str(current, UserFields.username),
          );
          if (previous != UsernamePolicy.normalize(base.username)) {
            throw StateError('username_changed');
          }
          final index = _db.collection(UsernameIndex.collection);
          final claim = index.doc(next.username);
          final reserved = await tx.get(claim);
          if (reserved.exists && reserved.data()?[UserFields.uid] != owner) {
            throw StateError('username_taken');
          }
          if (previous != next.username &&
              UsernamePolicy.validateFormat(previous).ok) {
            final old = index.doc(previous);
            if ((await tx.get(old)).data()?[UserFields.uid] == owner)
              tx.delete(old);
          }
          if (!reserved.exists) {
            tx.set(claim, {
              ...UsernameIndex.reservation(owner, next.username),
              UserFields.createdAt: NovaField.serverTimestamp(),
            });
          }
        }
        if (privatePatch.isNotEmpty) {
          tx.set(
            ref.collection('private').doc('profile'),
            privatePatch,
            merge: true,
          );
        }
        List<ProfileConnection>? connections;
        if (removedConnections.isNotEmpty) {
          connections = (current['connections'] as List? ?? const [])
              .whereType<Map>()
              .map(ProfileConnection.fromMap)
              .toList();
          for (final removed in removedConnections) {
            final index = connections.indexWhere(
              (row) =>
                  row.type == removed.type &&
                  row.label == removed.label &&
                  row.verified == removed.verified &&
                  row.url == removed.url,
            );
            if (index < 0) throw StateError('connection_changed');
            connections.removeAt(index);
          }
        }
        tx.update(ref, {
          ...patch,
          if (removedConnections.isNotEmpty)
            'removeProfileConnections': [
              for (final connection in removedConnections) connection.toMap(),
            ],
          if (selections.isNotEmpty)
            'profileSelections': {
              for (final entry in selections.entries)
                entry.key.name: entry.value.after,
            },
          if (rename) UserFields.usernameChangedAt: NovaField.serverTimestamp(),
          UserFields.updatedAt: NovaField.serverTimestamp(),
          UserFields.lastActive: NovaField.serverTimestamp(),
        });
        return (account: current, connections: connections);
      });
      if (revision != _identityRevision) return false;
      _pendingProfile = false;
      final before = saved.account[UserFields.updatedAt];
      final live = _profileUpdatedAt;
      // A later full snapshot can arrive before the HTTP acknowledgement.
      // Do not restore the transaction's older copy of unrelated fields.
      final newerSnapshot = live != null && (before is! Timestamp || live.compareTo(before) > 0);
      if (!newerSnapshot) {
        _applyAccount({...saved.account, ...patch});
        if (rename) _usernameChangedAt = DateTime.now();
      }
      if (saved.connections case final connections? when !newerSnapshot) {
        _connections = connections;
        _account['connections'] = [
          for (final connection in connections) connection.toMap(),
        ];
      }
      if (!_profile.shareActivity) _account.remove('liveActivity');
      profileNotifier.value = _profile.copy();
    } on StateError catch (error) {
      if (error.message == 'username_taken') {
        onFailure?.call(ProfileSaveFailure.usernameTaken);
      } else if (error.message.endsWith('_changed')) {
        onFailure?.call(ProfileSaveFailure.conflict);
      } else {
        rethrow;
      }
      return false;
    } on FirebaseException catch (error) {
      final reason = switch (error.code) {
        'aborted' => ProfileSaveFailure.conflict,
        'already-exists' when rename => ProfileSaveFailure.usernameTaken,
        'permission-denied' when error.message == 'decoration_locked' =>
          ProfileSaveFailure.locked,
        _ => error,
      };
      onFailure?.call(reason);
      Logs.app.log('[SOCIAL] profile save failed: ${error.code}');
      return false;
    } on Exception catch (error) {
      onFailure?.call(error);
      Logs.app.log('[SOCIAL] profile save failed: ${error.runtimeType}');
      return false;
    }
    try {
      final box = await _box();
      if (revision != _identityRevision) return false;
      await box.putAll({
        '$_profileKey:$owner': _profile.toMap(),
        '$_pendingSyncKey:$owner': false,
      });
    } catch (error) {
      Logs.app.log('[SOCIAL] profile cache failed: ${error.runtimeType}');
    }
    return revision == _identityRevision;
  }

  Stream<Map<String, dynamic>?> watchProfileDocument(String targetUid) {
    final revision = _identityRevision;
    if (!validProfileUid(targetUid)) return Stream.value(null);
    if (targetUid == _uid) {
      return Stream.multi((sink) {
        void publish() {
          sink.add(revision == _identityRevision ? accountDocument : null);
        }

        profileNotifier.addListener(publish);
        sink.onCancel = () => profileNotifier.removeListener(publish);
        publish();
      });
    }
    if (!_useNova) return Stream.value(null);
    return _db
        .collection('users')
        .doc(targetUid)
        .snapshots(serverOnly: true)
        .map((snap) {
          if (revision != _identityRevision) return null;
          final data = snap.data();
          if (data == null) {
            redactUserProfile(targetUid);
          } else {
            rememberUserProfile(targetUid, data);
          }
          return data;
        }).handleError((Object error, StackTrace stack) {
          if (revision == _identityRevision && error is FirebaseException &&
              const {'permission-denied', 'unauthenticated'}.contains(error.code)) {
            redactUserProfile(targetUid);
          }
          Error.throwWithStackTrace(error, stack);
        });
  }

  Stream<UserProfile?> watchUserProfile(String targetUid) =>
      watchProfileDocument(targetUid)
          .map((data) => data == null ? null : UserProfile.fromMap(data));

  Future<List<LeaderboardEntry>> fetchLeaderboard(
    LeaderboardMetric metric, {
    int limit = 50,
  }) async {
    if (!_useNova) return const [];
    try {
      NovaQuery query = _db.collection('users');
      if (metric == LeaderboardMetric.activity) {
        query = query
            .where('episodesWatched', isGreaterThan: 0)
            .orderBy('episodesWatched', descending: true);
      } else {
        query = query.orderBy('createdAt', descending: false);
      }
      final snap = await query.limit(limit).get();
      return snap.docs.map((doc) {
        final data = doc.data();
        rememberUserProfile(doc.id, data);
        final short = doc.id.length < 4 ? doc.id.length : 4;
        final name = UserRead.nameOf(
          data,
          "Otaku-${doc.id.substring(0, short)}",
        );
        return LeaderboardEntry(
          uid: doc.id,
          nickname: name,
          username: UserRead.str(data, UserFields.username),
          avatar: UserRead.avatarOf(data),
          badge: UserRead.str(data, UserFields.badge),
          role: UserRead.str(data, UserFields.role),
          verified:
              UserRead.str(data, UserFields.status).toLowerCase() ==
              UserDefaults.statusVerified.toLowerCase(),
          level: UserRead.integer(data, 'level'),
          clanTag: UserRead.str(data, 'clanId').isEmpty
              ? ''
              : UserRead.str(data, 'clanTag'),
          episodesWatched: UserRead.integer(data, 'episodesWatched'),
          createdAt: (data[UserFields.createdAt] as Timestamp?)?.toDate(),
          isCurrentUser: doc.id == _uid,
        );
      }).toList();
    } catch (err) {
      Logs.app.log("[SOCIAL] leaderboard fetch failed: ${err.toString()}");
      return const [];
    }
  }

  Stream<({String? saved, String? local})> watchPrivateNote(String owner) async* {
    if (memberUid != owner) return;
    final box = await _box();
    if (memberUid != owner) return;
    final ref = _db.doc('users/$owner/private/profile');
    await for (final snapshot in ref.snapshots(serverOnly: true)) {
      if (memberUid != owner) return;
      final saved = snapshot.data()?['note'];
      if (saved != null && saved is! String) throw const FormatException('invalid_response');
      final local = box.get('note_$owner') as String?;
      yield (saved: saved as String?, local: local == saved || local == '' ? null : local);
    }
  }

  Future<void> savePrivateNote(String owner, String? original, String note, {String? local}) async {
    if (memberUid != owner) throw const FormatException('account_changed');
    final ref = _db.doc('users/$owner/private/profile');
    await _db.runTransaction((tx) async {
      final saved = (await tx.get(ref)).data()?['note'];
      if (memberUid != owner) throw const FormatException('account_changed');
      if (saved == note) return;
      if (saved != original) throw ProfileSaveFailure.conflict;
      tx.set(ref, {'note': note}, merge: true);
    });
    if (local == null) return;
    try {
      final box = await _box();
      if (box.get('note_$owner') == local) await box.delete('note_$owner');
    } on HiveError catch (error) {
      Logs.app.log('[SOCIAL] local note cleanup failed: ${error.runtimeType}');
    }
  }

  Future<void> unlockCosmetic(String id) async {
    final owner = memberUid;
    if (owner == null) throw const FormatException('account_changed');
    if (_ownedCosmetics.contains(id)) return;
    final result = await callAsMember(owner, 'orbsUnlockCosmetic', {'id': id});
    if (!const {'owned', 'unlocked'}.contains(result['status']) ||
        result['balance'] is! int) {
      throw const FormatException('invalid_response');
    }
    if (_ownedCosmetics.add(id)) profileNotifier.value = _profile.copy();
  }

  String? get memberUid {
    if (!_useNova || _anonymous) return null;
    final user = FirebaseAuth.instance.currentUser;
    return user != null && !user.isAnonymous && user.uid == _uid
        ? user.uid
        : null;
  }

  Stream<int> watchFriendCount() {
    final owner = memberUid;
    if (owner == null) return const Stream.empty();
    return _db.collection('users/$owner/friends')
        .where('status', isEqualTo: 'accepted')
        .countSnapshots()
        .where((_) => owner == memberUid);
  }

  Stream<FriendWindow> watchFriends({
    required String status,
    required int limit,
  }) {
    final owner = memberUid;
    const empty = (items: <FriendEntry>[], cached: false);
    if (owner == null) return Stream.value(empty);
    final user = _db.collection('users').doc(owner);
    final query = status == 'blocked'
        ? user.collection('blocks').orderBy('createdAt', descending: true)
        : user
              .collection('friends')
              .where('status', isEqualTo: status)
              .orderBy('since', descending: true);
    return query.limit(limit).snapshots().map((snap) {
      if (owner != memberUid) return empty;
      return (
        items: [
          for (final doc in snap.docs)
            if (doc.id != owner)
              status == 'blocked'
                  ? FriendEntry(uid: doc.id, status: status)
                  : FriendEntry.fromMap(doc.id, snap.fromCache
                      ? {...doc.data(), 'avatar': ''}
                      : doc.data()),
        ],
        cached: snap.fromCache,
      );
    });
  }

  Stream<String> watchFriendStatus(String peer) {
    final owner = memberUid;
    if (owner == null || owner == peer || !validProfileUid(peer)) {
      return Stream.value('unavailable');
    }
    final users = _db.collection('users');
    final me = users.doc(owner);
    late StreamController<String> output;
    final subscriptions = <StreamSubscription>[];
    Timer? initialTimeout;
    String? status;
    bool? blocked, unavailable;
    void emit() {
      if (owner != memberUid ||
          status == null ||
          blocked == null ||
          unavailable == null)
        return;
      initialTimeout?.cancel();
      output.add(
        blocked!
            ? 'blocked'
            : unavailable!
            ? 'unavailable'
            : status!,
      );
    }

    output = StreamController<String>(
      onListen: () {
        initialTimeout = Timer(const Duration(seconds: 8), () {
          output.addError(TimeoutException('friend_status_unavailable'));
        });
        subscriptions.add(
          me.collection('friends').doc(peer).snapshots(serverOnly: true).listen(
            (doc) {
              status = UserRead.str(doc.data() ?? const {}, 'status');
              emit();
            },
            onError: output.addError,
          ),
        );
        subscriptions.add(
          me.collection('blocks').doc(peer).snapshots(serverOnly: true).listen((
            doc,
          ) {
            blocked = doc.exists;
            emit();
          }, onError: output.addError),
        );
        subscriptions.add(
          users
              .doc(peer)
              .collection('blocks')
              .doc(owner)
              .snapshots(serverOnly: true)
              .listen((doc) {
                unavailable = doc.exists;
                emit();
              }, onError: output.addError),
        );
      },
      onCancel: () async {
        initialTimeout?.cancel();
        await Future.wait([
          for (final subscription in subscriptions) subscription.cancel(),
        ]);
      },
    );
    return output.stream.distinct();
  }

  Future<Map<String, dynamic>> callAsMember(
    String owner,
    String name,
    Map<String, dynamic> data,
  ) async {
    if (memberUid != owner) throw const FormatException('account_changed');
    const timeout = Duration(seconds: 20);
    final result = await novaMemberCall(name, timeout, {
      ...data,
      'owner': owner,
    });
    if (memberUid != owner) throw const FormatException('account_changed');
    return result;
  }

  Future<void> changeFriendship(
    String owner,
    String peer,
    FriendAction action,
  ) async {
    if (owner == peer || !validProfileUid(peer))
      throw ArgumentError.value(peer);
    final result = await callAsMember(owner, 'friendshipChange', {
      'peer': peer,
      'action': action.name,
    });
    if (result['ok'] != true) throw const NovaMemberException('internal', 'invalid_response');
  }

  Future<FriendPage> discoverFriends({
    required String owner,
    required FriendDiscovery mode,
    String? peer,
    String? query,
    Map<String, dynamic>? after,
  }) async {
    final result = await callAsMember(owner, 'friendshipDiscover', {
      'mode': mode.name,
      if (peer != null) 'peer': peer,
      if (query != null) 'query': query,
      if (after != null) 'after': after,
    });
    final next = result['next'], rows = result['items'];
    if (rows is! List || (next != null && (next is! Map<String, dynamic> || next['uid'] is! String))) {
      throw const NovaMemberException('internal', 'invalid_response');
    }
    final items = <FriendEntry>[];
    for (final row in rows) {
      if (row is! Map || row['uid'] is! String || !validProfileUid(row['uid'] as String)) {
        throw const NovaMemberException('internal', 'invalid_response');
      }
      items.add(FriendEntry.fromMap(row['uid'] as String, row));
    }
    return (items: items, next: next as Map<String, dynamic>?);
  }

  Future<List<String>> recentFriendSearches(
    String owner, {
    String? add,
    bool clear = false,
  }) async {
    final box = await _box();
    if (owner != memberUid) return const [];
    final key = 'friendSearches:$owner';
    if (clear) {
      await box.delete(key);
      return const [];
    }
    final recent =
        (box.get(key) as List?)?.whereType<String>().toList() ?? <String>[];
    if (add != null && add.isNotEmpty && add.length <= 129) {
      recent.remove(add);
      recent.insert(0, add);
      if (recent.length > 6) recent.length = 6;
      await box.put(key, recent);
    }
    return recent;
  }

  NovaDocument _animeDoc(String key) => _db.collection('anime_social').doc(key);

  Stream<Map<String, int>> watchCounts(String key) {
    if (_useNova) {
      try {
        return _animeDoc(key).snapshots().map((snap) {
          final data = snap.data() ?? {};
          return {
            'likes': (data['likes'] ?? 0) as int,
            'dislikes': (data['dislikes'] ?? 0) as int,
          };
        });
      } catch (_) {}
    }

    _countsControllers[key] ??= StreamController<Map<String, int>>.broadcast();
    Future.microtask(() async {
      final counts = await _getLocalCounts(key);
      if (!_countsControllers[key]!.isClosed) {
        _countsControllers[key]!.add(counts);
      }
    });
    return _countsControllers[key]!.stream;
  }

  Future<Map<String, int>> _getLocalCounts(String key) async {
    final box = await _box();
    final likes = (box.get("social_likes_$key") ?? 0) as int;
    final dislikes = (box.get("social_dislikes_$key") ?? 0) as int;
    return {'likes': likes, 'dislikes': dislikes};
  }

  Future<int> getMyVote(String key) async {
    if (_useNova && _uid != null) {
      try {
        final snap = await _animeDoc(key).collection('votes').doc(_uid).get();
        return (snap.data()?['value'] ?? 0) as int;
      } catch (_) {}
    }
    final box = await _box();
    return (box.get("social_my_vote_${key}_$_uid") ?? 0) as int;
  }

  Future<int> setVote(String key, int value) async {
    if (_useNova && _uid != null) {
      final animeRef = _animeDoc(key);
      final voteRef = animeRef.collection('votes').doc(_uid);
      return _db.runTransaction((tx) async {
        final voteSnap = await tx.get(voteRef);
        final prev = (voteSnap.data()?['value'] ?? 0) as int;
        final applied = prev == value ? 0 : value;
        int delta(int side) =>
            (applied == side ? 1 : 0) - (prev == side ? 1 : 0);
        tx.set(animeRef, {
          'likes': NovaField.increment(delta(1)),
          'dislikes': NovaField.increment(delta(-1)),
        }, merge: true);
        if (applied == 0) {
          tx.delete(voteRef);
        } else {
          tx.set(voteRef, {'value': applied});
        }
        return applied;
      });
    }

    final box = await _box();
    final prev = (box.get("social_my_vote_${key}_$_uid") ?? 0) as int;
    int applied = value;
    if (prev == value) applied = 0;

    int likes = (box.get("social_likes_$key") ?? 0) as int;
    int dislikes = (box.get("social_dislikes_$key") ?? 0) as int;

    if (prev == 1) likes = (likes - 1).clamp(0, 999999);
    if (prev == -1) dislikes = (dislikes - 1).clamp(0, 999999);
    if (applied == 1) likes += 1;
    if (applied == -1) dislikes += 1;

    await box.put("social_my_vote_${key}_$_uid", applied);
    await box.put("social_likes_$key", likes);
    await box.put("social_dislikes_$key", dislikes);

    if (_countsControllers.containsKey(key)) {
      _countsControllers[key]!.add({'likes': likes, 'dislikes': dislikes});
    }

    return applied;
  }

  Stream<List<SocialComment>> watchComments(String key) {
    if (_useNova) {
      try {
        return _animeDoc(key)
            .collection('comments')
            .orderBy('createdAt', descending: true)
            .limit(200)
            .snapshots()
            .map((snap) {
              final comments = snap.docs.map(SocialComment.fromDoc).toList();
              unawaited(
                hydrateUserProfiles(comments.map((comment) => comment.uid)),
              );
              return comments;
            });
      } catch (_) {}
    }

    _commentControllers[key] ??=
        StreamController<List<SocialComment>>.broadcast();
    Future.microtask(() async {
      final comments = await _getLocalComments(key);
      if (!_commentControllers[key]!.isClosed) {
        _commentControllers[key]!.add(comments);
      }
    });
    return _commentControllers[key]!.stream;
  }

  Future<List<SocialComment>> _getLocalComments(String key) async {
    final box = await _box();
    final rawList = box.get("social_comments_$key") as List?;
    if (rawList == null) return [];
    return rawList
        .map(
          (e) => SocialComment.fromMap(
            Map<String, dynamic>.from(e as Map),
            (e['id'] ?? '').toString(),
          ),
        )
        .toList()
      ..sort(
        (a, b) =>
            (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)),
      );
  }

  Future<void> addComment(String key, String text) async {
    if (text.trim().isEmpty) return;

    if (_useNova && _uid != null) {
      await _animeDoc(key).collection('comments').add({
        'uid': _uid,
        'nickname': nickname,
        'avatar': avatar.startsWith('data:') ? '' : avatar,
        'text': text.trim(),
        'createdAt': NovaField.serverTimestamp(),
      });
      return;
    }

    final box = await _box();
    final rawList = (box.get("social_comments_$key") as List?) ?? [];
    final newList = List<Map<String, dynamic>>.from(
      rawList.map((e) => Map<String, dynamic>.from(e as Map)),
    );

    final newComment = SocialComment(
      id: "comment_${DateTime.now().millisecondsSinceEpoch}",
      uid: _uid ?? "local",
      nickname: nickname,
      avatar: avatar.startsWith('data:') ? '' : avatar,
      text: text.trim(),
      createdAt: DateTime.now(),
    );

    newList.add(newComment.toMap()..['id'] = newComment.id);
    await box.put("social_comments_$key", newList);

    if (_commentControllers.containsKey(key)) {
      final comments =
          newList
              .map((e) => SocialComment.fromMap(e, (e['id'] ?? '').toString()))
              .toList()
            ..sort(
              (a, b) => (b.createdAt ?? DateTime(0)).compareTo(
                a.createdAt ?? DateTime(0),
              ),
            );
      _commentControllers[key]!.add(comments);
    }
  }
}
