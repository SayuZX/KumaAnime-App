import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/auth/services/username_policy.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/features/nchat/services/space_service.dart';

enum ClanNameIssue { invalid, reserved, inappropriate, taken }

class ClanService {
  ClanService._();

  static final ClanService instance = ClanService._();

  static final RegExp _nameChars = RegExp(r'^[A-Za-z0-9 ._-]+$');
  static final RegExp _tagChars = RegExp(r'^[A-Za-z0-9]{3,5}$');

  NovaStore get _db => NovaStore.instance;

  bool get available =>
      FirebaseBootstrap.supportsMobile && FirebaseBootstrap.initialized;

  String? get uid => available ? FirebaseAuth.instance.currentUser?.uid : null;

  ClanConfig _config = const ClanConfig();
  DateTime? _configLoadedAt;

  ClanConfig get cachedConfig => _config;

  Future<ClanConfig> config({bool refresh = false}) async {
    final fresh =
        _configLoadedAt != null &&
        DateTime.now().difference(_configLoadedAt!) <
            const Duration(minutes: 5);
    if (!available || (fresh && !refresh)) return _config;
    try {
      final snap = await _db.collection('app_config').doc('clans').get();
      _config = ClanConfig.fromMap(snap.data());
      _configLoadedAt = DateTime.now();
    } catch (err) {
      Logs.messages.log('[CLAN] config read failed: $err');
    }
    return _config;
  }

  static String nameKey(String name) =>
      name.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  static String cleanName(String raw) =>
      raw.replaceAll(RegExp(r'\s+'), ' ').trim();

  static ClanNameIssue? checkName(String raw) {
    final name = cleanName(raw);
    if (name.length < 3 ||
        name.length > 24 ||
        !_nameChars.hasMatch(name) ||
        nameKey(name).length < 3) {
      return ClanNameIssue.invalid;
    }
    if (UsernamePolicy.isReserved(name)) return ClanNameIssue.reserved;
    if (UsernamePolicy.isInappropriate(name))
      return ClanNameIssue.inappropriate;
    return null;
  }

  static ClanNameIssue? checkTag(String raw) {
    final tag = raw.trim();
    if (!_tagChars.hasMatch(tag)) return ClanNameIssue.invalid;
    if (UsernamePolicy.isReserved(tag)) return ClanNameIssue.reserved;
    if (UsernamePolicy.isInappropriate(tag)) return ClanNameIssue.inappropriate;
    return null;
  }

  Future<bool> nameAvailable(String name) =>
      _indexFree('clan_names', nameKey(cleanName(name)));

  Future<bool> tagAvailable(String tag) =>
      _indexFree('clan_tags', tag.trim().toLowerCase());

  Future<bool> _indexFree(String collection, String key) async {
    if (!available || key.isEmpty) return true;
    try {
      final snap = await _db.collection(collection).doc(key).get();
      return !snap.exists;
    } catch (err) {
      Logs.messages.log('[CLAN] $collection lookup failed: $err');
      return true;
    }
  }

  Stream<int> watchRegistrationBalance() {
    final owner = uid;
    if (owner == null) return Stream.value(0);
    return _db
        .collection('orb_wallets')
        .doc(owner)
        .snapshots()
        .where((_) => owner == uid)
        .map((snapshot) => (snapshot.data()?['balance'] as num?)?.toInt() ?? 0)
        .distinct();
  }

  Stream<UserLevel?> watchUserLevel(String userId) {
    if (!available || userId.isEmpty) return Stream.value(null);
    return _db.collection('users').doc(userId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return UserLevel.fromMap(userId, doc.data()!);
    });
  }

  Stream<Clan?> watchClan(String clanId) {
    if (!available || clanId.isEmpty) return Stream.value(null);
    return _db.collection('clans').doc(clanId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return Clan.fromMap(doc.data()!, doc.id);
    });
  }

  Future<Clan?> getClan(String clanId) async {
    if (!available || clanId.isEmpty) return null;
    try {
      final doc = await _db.collection('clans').doc(clanId).get();
      return doc.exists ? Clan.fromMap(doc.data()!, doc.id) : null;
    } catch (err) {
      Logs.messages.log('[CLAN] getClan failed: $err');
      return null;
    }
  }

  Stream<List<ClanMember>> watchMembers(String clanId) {
    if (!available || clanId.isEmpty) return Stream.value(const []);
    return _db
        .collection('clans')
        .doc(clanId)
        .collection('members')
        .orderBy('xp', descending: true)
        .snapshots(serverOnly: true)
        .map(
          (snap) => snap.docs
              .map((doc) => ClanMember.fromMap(doc.data(), doc.id))
              .toList(growable: false),
        );
  }

  Stream<List<ClanJoinRequest>> watchRequests(String clanId) {
    if (!available || clanId.isEmpty) return Stream.value(const []);
    return _db
        .collection('clans')
        .doc(clanId)
        .collection('requests')
        .snapshots(serverOnly: true)
        .map((snap) {
          final list = snap.docs
              .map((doc) => ClanJoinRequest.fromMap(doc.data(), doc.id))
              .toList();
          list.sort(
            (a, b) => (a.createdAt ?? DateTime(0)).compareTo(
              b.createdAt ?? DateTime(0),
            ),
          );
          return list;
        });
  }

  Stream<bool> watchMyRequest(String clanId) {
    final me = uid;
    if (me == null || clanId.isEmpty) return Stream.value(false);
    return _db
        .collection('clans')
        .doc(clanId)
        .collection('requests')
        .doc(me)
        .snapshots()
        .map((doc) => doc.exists);
  }

  Future<DateTime?> kickCooldownUntil(String clanId) async {
    final me = uid;
    if (me == null || clanId.isEmpty) return null;
    try {
      final doc = await _db
          .collection('clans')
          .doc(clanId)
          .collection('bans')
          .doc(me)
          .get();
      final until = (doc.data()?['until'] as Timestamp?)?.toDate();
      return until != null && until.isAfter(DateTime.now()) ? until : null;
    } catch (err) {
      Logs.messages.log('[CLAN] ban lookup failed: $err');
      return null;
    }
  }

  Future<DateTime?> createCooldownUntil() async {
    final me = uid;
    if (me == null) return null;
    try {
      final doc = await _db.collection('clan_cooldowns').doc(me).get();
      final until = (doc.data()?['createUnlockAt'] as Timestamp?)?.toDate();
      return until != null && until.isAfter(DateTime.now()) ? until : null;
    } catch (err) {
      Logs.messages.log('[CLAN] cooldown lookup failed: $err');
      return null;
    }
  }

  Stream<ClanWorldState?> watchWorld(String clanId) {
    if (!available || clanId.isEmpty) return Stream.value(null);
    return _db
        .collection('clans')
        .doc(clanId)
        .collection('world')
        .doc('state')
        .snapshots(serverOnly: true)
        .map((doc) {
          final data = doc.data();
          return data == null ? null : ClanWorldState.fromMap(data);
        });
  }

  Future<({String seasonId, int day, Duration untilReset})> guildCalendar(
    String owner,
    String clanId,
  ) async {
    final data = await SocialService.instance.callAsMember(
      owner,
      'nchatGuild',
      {'action': 'calendar', 'id': clanId},
    );
    final now = data['now'];
    final resetAt = data['resetAt'];
    final seasonId = data['seasonId'];
    if (now is! int ||
        resetAt is! int ||
        resetAt <= now ||
        seasonId is! String) {
      throw const FormatException('invalid_guild_calendar');
    }
    return (
      seasonId: seasonId,
      day: now ~/ Duration.millisecondsPerDay,
      untilReset: Duration(milliseconds: resetAt - now),
    );
  }

  Stream<List<ClanSeasonRank>> watchSeasonRanking(
    String seasonId, {
    int limit = 50,
  }) {
    if (!available || seasonId.isEmpty) return Stream.value(const []);
    return _db
        .collection('world_seasons')
        .doc(seasonId)
        .collection('clans')
        .orderBy('score', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => [
            for (final doc in snap.docs)
              ClanSeasonRank.fromMap(doc.id, doc.data()),
          ],
        );
  }

  Stream<List<Clan>> watchLeaderboard({int limit = 50}) {
    if (!available) return Stream.value(const []);
    return _db
        .collection('clans')
        .orderBy('totalXp', descending: true)
        .limit(limit)
        .snapshots()
        .map(
          (snap) => [
            for (final doc in snap.docs) Clan.fromMap(doc.data(), doc.id),
          ],
        );
  }

  Future<List<Clan>> browsePublic({
    String query = '',
    int limit = 30,
    Clan? after,
  }) async {
    if (!available) return const [];
    final key = nameKey(query);
    NovaQuery q = _db.collection('clans').where('privacy', isEqualTo: 'public');
    q = key.isEmpty
        ? q
              .orderBy('totalXp', descending: true)
              .orderBy(NovaField.documentId, descending: true)
        : q
              .where('nameKey', isGreaterThanOrEqualTo: key)
              .where('nameKey', isLessThan: '$key\uf8ff')
              .orderBy('nameKey')
              .orderBy(NovaField.documentId);
    if (after != null) {
      q = q.startAfter([
        key.isEmpty ? after.totalXp : nameKey(after.name),
        after.id,
      ]);
    }
    final snap = await q.limit(limit).get();
    return [for (final doc in snap.docs) Clan.fromMap(doc.data(), doc.id)];
  }

  Future<ClanInvite?> resolveInvite(String token) async {
    if (!available || token.isEmpty) return null;
    try {
      final doc = await _db.collection('clan_invites').doc(token).get();
      final data = doc.data();
      if (data == null) return null;
      return ClanInvite(
        token: token,
        clanId: (data['clanId'] ?? '').toString(),
        clanName: (data['clanName'] ?? '').toString(),
        expiresAt: (data['expiresAt'] as Timestamp?)?.toDate(),
      );
    } catch (err) {
      Logs.messages.log('[CLAN] resolveInvite failed: $err');
      return null;
    }
  }

  Future<bool> reportClan(
    String clanId,
    String reason, {
    String details = '',
  }) async {
    final me = uid;
    if (me == null || clanId.isEmpty) return false;
    try {
      await SpaceService.call(
        'reportClan',
        id: clanId,
        data: {'reason': reason, 'details': details.trim()},
      );
      return true;
    } catch (err) {
      Logs.messages.log('[CLAN] report failed: $err');
      return false;
    }
  }

  Future<Map<String, dynamic>> _call(
    String action,
    Map<String, dynamic> data,
  ) async {
    final social = SocialService.instance;
    final owner = social.memberUid;
    if (owner == null) {
      throw const MonetizationException('unauthenticated', 'sign_in_required');
    }
    try {
      return await social.callAsMember(owner, 'nchatClan', {
        ...data,
        'action': action,
      });
    } on NovaMemberException catch (error) {
      throw MonetizationException(error.code, error.message);
    }
  }

  Future<String> create({
    required String name,
    required String tag,
    required ClanPrivacy privacy,
    bool autoAccept = false,
    String description = '',
    String motto = '',
    String emblem = 'sun',
    String iconUrl = '',
    String bannerUrl = '',
  }) async {
    final res = await _call('clan.create', {
      'name': cleanName(name),
      'tag': tag.trim(),
      'privacy': privacy.name,
      'autoAccept': autoAccept,
      'description': description.trim(),
      'motto': motto.trim(),
      'emblem': emblem,
      'iconUrl': iconUrl,
      'bannerUrl': bannerUrl,
    });
    return (res['clanId'] ?? '').toString();
  }

  Future<void> update(
    String clanId, {
    String? name,
    String? description,
    String? motto,
    String? emblem,
    String? iconUrl,
    String? bannerUrl,
    ClanPrivacy? privacy,
    bool? autoAccept,
  }) => _call('clan.update', {
    'clanId': clanId,
    if (name != null) 'name': cleanName(name),
    if (description != null) 'description': description.trim(),
    if (motto != null) 'motto': motto.trim(),
    if (emblem != null) 'emblem': emblem,
    if (iconUrl != null) 'iconUrl': iconUrl,
    if (bannerUrl != null) 'bannerUrl': bannerUrl,
    if (privacy != null) 'privacy': privacy.name,
    if (autoAccept != null) 'autoAccept': autoAccept,
  });

  /// Returns `joined` or `requested`.
  Future<String> join(String clanId) async {
    final res = await _call('clan.join', {'clanId': clanId});
    return (res['status'] ?? '').toString();
  }

  Future<void> cancelRequest(String clanId) =>
      _call('clan.cancelRequest', {'clanId': clanId});

  Future<void> respondRequest(String clanId, String userId, bool accept) =>
      _call('clan.respondRequest', {
        'clanId': clanId,
        'uid': userId,
        'accept': accept,
      });

  Future<void> addMember(String clanId, String userId) =>
      _call('clan.addMember', {'clanId': clanId, 'uid': userId});

  Future<ClanInvite> createInvite(String clanId) async {
    final res = await _call('clan.createInvite', {'clanId': clanId});
    return ClanInvite(
      token: (res['token'] ?? '').toString(),
      clanId: clanId,
      expiresAt: DateTime.tryParse((res['expiresAt'] ?? '').toString()),
    );
  }

  Future<int> revokeInvites(String clanId) async {
    final res = await _call('clan.revokeInvites', {'clanId': clanId});
    return (res['revoked'] as num?)?.toInt() ?? 0;
  }

  /// Returns the joined clan id.
  Future<String> joinWithInvite(String token) async {
    final res = await _call('clan.joinWithInvite', {'token': token});
    return (res['clanId'] ?? '').toString();
  }

  Future<void> kick(String clanId, String userId) =>
      _call('clan.kick', {'clanId': clanId, 'uid': userId});

  Future<void> setRole(String clanId, String userId, ClanMemberRole role) =>
      _call('clan.setRole', {
        'clanId': clanId,
        'uid': userId,
        'role': role.name,
      });

  Future<void> transfer(String clanId, String userId) =>
      _call('clan.transfer', {'clanId': clanId, 'uid': userId});

  /// A leader with no deputy or officer gets `leader_must_confirm_disband` until
  /// [confirmDisband] is set; the result then reports `disbanded`.
  Future<ClanActionResult> leave({
    required String clanId,
    bool confirmDisband = false,
  }) async {
    final res = await _call('clan.leave', {
      'clanId': clanId,
      'confirmDisband': confirmDisband,
    });
    return ClanActionResult((res['status'] ?? '').toString(), res);
  }

  Future<void> disband(String clanId) =>
      _call('clan.disband', {'clanId': clanId});

  static String reasonOf(Object error) =>
      error is MonetizationException ? error.reason : 'internal_error';
}
