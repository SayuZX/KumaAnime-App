import 'dart:math' as math;

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/social/xpService.dart';

enum ClanMemberRole {
  leader,
  viceLeader,
  officer,
  member;

  static ClanMemberRole? tryParse(String? raw) {
    for (final role in values) {
      if (role.name == raw) return role;
    }
    return null;
  }

  int get rank => switch (this) {
    ClanMemberRole.leader => 4,
    ClanMemberRole.viceLeader => 3,
    ClanMemberRole.officer => 2,
    ClanMemberRole.member => 1,
  };
}

enum ClanPrivacy {
  public,
  invite,
  closed;

  static ClanPrivacy parse(String? raw) {
    for (final value in values) {
      if (value.name == raw) return value;
    }
    return ClanPrivacy.public;
  }
}

/// Mirrors the permission table enforced by `ClanApi` in tools/clan_api.gs.
class ClanPermissions {
  const ClanPermissions(this.role);

  final ClanMemberRole? role;

  bool get isMember => role != null;
  bool get isLeader => role == ClanMemberRole.leader;
  bool get isOfficerOrAbove => (role?.rank ?? 0) >= ClanMemberRole.officer.rank;

  bool get canEditInfo => isLeader;
  bool get canManageOfficers => isLeader || role == ClanMemberRole.viceLeader;
  bool get canTransfer => isLeader;
  bool get canDisband => isLeader;
  bool get canInvite => isOfficerOrAbove;
  bool get canReviewRequests => isOfficerOrAbove;
  bool get canAddMembers => isOfficerOrAbove;
  bool get canChat => isMember;

  bool canAssign(ClanMemberRole target, ClanMemberRole next) =>
      canManageOfficers && target != next && canKick(target) && canKick(next);

  bool canKick(ClanMemberRole target) =>
      isOfficerOrAbove && target.rank < (role?.rank ?? 0);
}

class ClanConfig {
  const ClanConfig({
    this.createCost = 250,
    this.kickCooldownHours = 24,
    this.disbandCooldownHours = 72,
    this.baseCapacity = 20,
    this.capacityPerLevel = 5,
    this.maxCapacity = 100,
    this.levelXpUnit = 1000,
    this.inviteTtlHours = 168,
  });

  final int createCost;
  final int kickCooldownHours;
  final int disbandCooldownHours;
  final int baseCapacity;
  final int capacityPerLevel;
  final int maxCapacity;
  final int levelXpUnit;
  final int inviteTtlHours;

  factory ClanConfig.fromMap(Map<String, dynamic>? map) {
    const d = ClanConfig();
    int read(String key, int fallback) {
      final value = map?[key];
      return value is num && value >= 0 ? value.toInt() : fallback;
    }

    return ClanConfig(
      createCost: read('createCost', d.createCost),
      kickCooldownHours: read('kickCooldownHours', d.kickCooldownHours),
      disbandCooldownHours: read(
        'disbandCooldownHours',
        d.disbandCooldownHours,
      ),
      baseCapacity: read('baseCapacity', d.baseCapacity),
      capacityPerLevel: read('capacityPerLevel', d.capacityPerLevel),
      maxCapacity: read('maxCapacity', d.maxCapacity),
      levelXpUnit: read('levelXpUnit', d.levelXpUnit),
      inviteTtlHours: read('inviteTtlHours', d.inviteTtlHours),
    );
  }

  int levelFor(int totalXp) {
    final unit = math.max(1, levelXpUnit);
    return 1 + math.sqrt(math.max(0, totalXp) / unit).floor();
  }

  int capacityFor(int totalXp) => math.min(
    maxCapacity,
    baseCapacity + capacityPerLevel * (levelFor(totalXp) - 1),
  );

  /// Total XP at which [level] is reached.
  int xpForLevel(int level) {
    final steps = math.max(0, level - 1);
    return math.max(1, levelXpUnit) * steps * steps;
  }

  double levelProgress(int totalXp) {
    final level = levelFor(totalXp);
    final start = xpForLevel(level);
    final end = xpForLevel(level + 1);
    if (end <= start) return 1;
    return ((totalXp - start) / (end - start)).clamp(0.0, 1.0);
  }
}

DateTime? _date(Object? raw) => raw is Timestamp ? raw.toDate() : null;

int _int(Object? raw) => raw is num ? raw.toInt() : 0;

String _str(Object? raw) => raw is String ? raw : '';

class ClanMember {
  final String uid;
  final ClanMemberRole role;
  final DateTime? joinedAt;
  final int xp;

  const ClanMember({
    required this.uid,
    required this.role,
    this.joinedAt,
    this.xp = 0,
  });

  /// Matches ClanApi.successorOf, including the tie-break for equal XP.
  static ClanMember? successor(Iterable<ClanMember> members) {
    ClanMember? first;
    for (final member in members) {
      if (member.role != ClanMemberRole.viceLeader &&
          member.role != ClanMemberRole.officer)
        continue;
      if (first == null || member._precedes(first)) first = member;
    }
    return first;
  }

  bool _precedes(ClanMember other) {
    if (role != other.role) return role.rank > other.role.rank;
    if (xp != other.xp) return xp > other.xp;
    final joined = joinedAt?.millisecondsSinceEpoch ?? 0;
    final otherJoined = other.joinedAt?.millisecondsSinceEpoch ?? 0;
    return joined == otherJoined
        ? uid.compareTo(other.uid) < 0
        : joined < otherJoined;
  }

  factory ClanMember.fromMap(Map<String, dynamic> map, [String? id]) {
    return ClanMember(
      uid: _str(map['uid']).isNotEmpty ? _str(map['uid']) : (id ?? ''),
      role: ClanMemberRole.tryParse(_str(map['role'])) ?? ClanMemberRole.member,
      joinedAt: _date(map['joinedAt']),
      xp: _int(map['xp']),
    );
  }
}

class Clan {
  final String id;
  final String name;
  final String tag;
  final String iconUrl;
  final String bannerUrl;
  final String description;
  final String motto;
  final String emblem;
  final String worldId;
  final int reputation;
  final String seasonId;
  final int seasonXp;
  final List<String> achievements;
  final ClanPrivacy privacy;
  final bool autoAccept;
  final String leaderUid;
  final int memberCount;
  final int totalXp;
  final String chatId;
  final DateTime? createdAt;

  const Clan({
    required this.id,
    required this.name,
    this.tag = '',
    this.iconUrl = '',
    this.bannerUrl = '',
    this.description = '',
    this.motto = '',
    this.emblem = '',
    this.worldId = '',
    this.reputation = 0,
    this.seasonId = '',
    this.seasonXp = 0,
    this.achievements = const [],
    this.privacy = ClanPrivacy.public,
    this.autoAccept = false,
    this.leaderUid = '',
    this.memberCount = 0,
    this.totalXp = 0,
    this.chatId = '',
    this.createdAt,
  });

  factory Clan.fromMap(Map<String, dynamic> map, [String? id]) {
    return Clan(
      id: _str(map['id']).isNotEmpty ? _str(map['id']) : (id ?? ''),
      name: _str(map['name']),
      tag: _str(map['tag']),
      iconUrl: _str(map['iconUrl']),
      bannerUrl: _str(map['bannerUrl']),
      description: _str(map['description']),
      motto: _str(map['motto']),
      emblem: _str(map['emblem']),
      worldId: _str(map['worldId']),
      reputation: _int(map['reputation']),
      seasonId: _str(map['seasonId']),
      seasonXp: _int(map['seasonXp']),
      achievements: _strings(map['achievements']),
      privacy: ClanPrivacy.parse(_str(map['privacy'])),
      autoAccept: map['autoAccept'] == true,
      leaderUid: _str(map['leaderUid']),
      memberCount: _int(map['memberCount']),
      totalXp: _int(map['totalXp']),
      chatId: _str(map['chatId']),
      createdAt: _date(map['createdAt']),
    );
  }
}

List<String> _strings(Object? raw) => raw is List
    ? raw
          .whereType<String>()
          .where((text) => text.isNotEmpty)
          .toList(growable: false)
    : const [];

Map<String, int> _counts(Object? raw) => raw is Map<String, dynamic>
    ? {
        for (final entry in raw.entries)
          if (entry.value is num) entry.key: _int(entry.value),
      }
    : const {};

typedef ClanWorldLog = ({DateTime time, String name, String text});

/// Member-only projection. The World server, never the client, awards claims.
class ClanWorldState {
  static const dailyGoals = {'gather': 12, 'build': 4, 'kill': 8, 'dungeon': 1};
  static const weeklyGoal = 7;

  final int treasury;
  final Map<String, int> warehouse;
  final Map<String, String> warehouseNames;
  final int level;
  final int radius;
  final String biome;
  final int buildings;
  final List<String> skills;
  final List<ClanWorldLog> log;
  final int _day;
  final int _week;
  final int _weekly;
  final Map<String, int> _progress;
  final List<String> _claimed;

  ClanWorldState.fromMap(Map<String, dynamic> map)
    : treasury = _int(map['treasury']),
      warehouse = _counts(map['warehouse']),
      warehouseNames =
          (map['warehouseNames'] as Map<String, dynamic>?)
              ?.cast<String, String>() ??
          const {},
      level = _int(map['level']),
      radius = _int(map['radius']),
      biome = _str(map['biome']),
      buildings = _int(map['buildings']),
      skills = _strings(map['skills']),
      _day = _int(map['day']),
      _week = _int(map['week']),
      _weekly = _int(map['weekly']),
      _progress = _counts(map['progress']),
      _claimed = _strings(map['claimed']),
      log = _history(map['log']);

  static List<ClanWorldLog> _history(Object? raw) {
    if (raw is! List) return const [];
    final events = <ClanWorldLog>[
      for (final item in raw.whereType<Map<String, dynamic>>())
        if (_int(item['time']) > 0 && _str(item['text']).isNotEmpty)
          (
            time: DateTime.fromMillisecondsSinceEpoch(
              _int(item['time']) * 1000,
            ),
            name: _str(item['name']),
            text: _str(item['text']),
          ),
    ];
    return events..sort((a, b) => b.time.compareTo(a.time));
  }

  static int utcDay(DateTime date) =>
      date.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  bool claimed(String key, int day) => _day == day && _claimed.contains(key);
  int progress(String key, int day) => _day == day ? (_progress[key] ?? 0) : 0;
  int weekly(int day) =>
      _week == (day + 3) ~/ 7 ? _weekly.clamp(0, weeklyGoal) : 0;
}

class ClanSeasonRank {
  final String id;
  final String name;
  final String tag;
  final int score;

  ClanSeasonRank.fromMap(this.id, Map<String, dynamic> map)
    : name = _str(map['name']),
      tag = _str(map['tag']),
      score = _int(map['score']);
}

class ClanJoinRequest {
  final String uid;
  final DateTime? createdAt;

  const ClanJoinRequest({required this.uid, this.createdAt});

  factory ClanJoinRequest.fromMap(Map<String, dynamic> map, String id) =>
      ClanJoinRequest(
        uid: _str(map['uid']).isNotEmpty ? _str(map['uid']) : id,
        createdAt: _date(map['createdAt']),
      );
}

class ClanInvite {
  final String token;
  final String clanId;
  final String clanName;
  final DateTime? expiresAt;

  const ClanInvite({
    required this.token,
    required this.clanId,
    this.clanName = '',
    this.expiresAt,
  });

  bool get expired => expiresAt == null || !expiresAt!.isAfter(DateTime.now());

  String get link => ClanInvite.linkFor(token);

  static String linkFor(String token) => 'kumaanime://clan?invite=$token';

  /// Accepts a bare token or any link carrying `invite=<token>`.
  static String? parseToken(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    final uri = Uri.tryParse(value);
    final fromQuery = uri?.queryParameters['invite'];
    final candidate = (fromQuery ?? value).trim().toLowerCase();
    return RegExp(r'^[a-z0-9]{6,32}$').hasMatch(candidate) ? candidate : null;
  }
}

/// A user's own membership as mirrored on `users/{uid}` by the backend.
class UserLevel {
  final String uid;
  final int xp;
  final int level;
  final String? clanId;
  final String clanTag;
  final ClanMemberRole? clanRole;

  const UserLevel({
    required this.uid,
    this.xp = 0,
    this.level = 0,
    this.clanId,
    this.clanTag = '',
    this.clanRole,
  });

  factory UserLevel.fromMap(String uid, Map<String, dynamic> map) {
    final clanId = _str(map['clanId']);
    final xp = _int(map['xp']);
    return UserLevel(
      uid: uid,
      xp: xp,
      level: map['xp'] is num && xp >= 0 ? XpService.instance.calculateLevel(xp) : _int(map['level']),
      clanId: clanId.isEmpty ? null : clanId,
      clanTag: clanId.isEmpty ? '' : _str(map['clanTag']),
      clanRole: clanId.isEmpty
          ? null
          : ClanMemberRole.tryParse(_str(map['clanRole'])),
    );
  }
}

class ClanActionResult {
  final String status;
  final Map<String, dynamic> data;

  const ClanActionResult(this.status, this.data);
}
