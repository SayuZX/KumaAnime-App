import 'package:flutter/foundation.dart';

bool _indonesian(String locale) =>
    locale == 'id' || locale.startsWith('id_') || locale.startsWith('id-');

@immutable
class BadgeEntry {
  const BadgeEntry({
    required this.id,
    required this.group,
    required this.asset,
    required this.nameEn,
    required this.nameId,
    this.requirementEn = '',
    this.requirementId = '',
    this.source = '',
    this.rarity = 'common',
    this.owned = false,
    this.hidden = false,
    this.limited = false,
    this.seasonal = false,
    this.exclusive = false,
    this.progress = 0,
    this.target = 1,
    this.obtainedAt,
    this.eventId,
  });

  final String id, group, asset, nameEn, nameId;
  final String requirementEn, requirementId, source, rarity;
  final bool owned, hidden, limited, seasonal, exclusive;
  final int progress, target;
  final int? obtainedAt;
  final String? eventId;

  String name(String locale) => _indonesian(locale) ? nameId : nameEn;
  String requirement(String locale) =>
      _indonesian(locale) ? requirementId : requirementEn;
}

typedef BadgeRankHistory = ({int rank, int at, int xp, String seasonId});
typedef BadgeClaimHistory = ({int at, int xp, List<String> badgeIds});

@immutable
class BadgeEvent {
  const BadgeEvent({
    required this.key,
    required this.id,
    required this.kind,
    required this.titleEn,
    required this.titleId,
    required this.descriptionEn,
    required this.descriptionId,
    required this.banner,
    required this.start,
    required this.end,
    required this.target,
    required this.progress,
    required this.eligible,
    required this.claimedAt,
    required this.xp,
    required this.badgeIds,
    required this.history,
  });

  final String key, id, kind, titleEn, titleId, descriptionEn, descriptionId;
  final String banner;
  final int start, end, target, progress, xp;
  final bool eligible;
  final int? claimedAt;
  final List<String> badgeIds;
  final List<BadgeClaimHistory> history;

  String title(String locale) => _indonesian(locale) ? titleId : titleEn;
  String description(String locale) =>
      _indonesian(locale) ? descriptionId : descriptionEn;
}

@immutable
class BadgeSnapshot {
  BadgeSnapshot({
    required this.uid,
    required this.now,
    required this.byId,
    required this.equipped,
    required this.fresh,
    required this.events,
    required this.missions,
    required this.xp,
    required this.rank,
    required this.seasonXp,
    required this.seasonRank,
    required this.level,
    required this.streak,
    required this.seasonEnd,
    required this.thresholds,
    required this.history,
    required this.seasonHistory,
    required this.multiplier,
    required this.dailyXpLimit,
  }) : inventory = List.unmodifiable(byId.values);

  final String uid;
  final int now;
  final Map<String, BadgeEntry> byId;
  final List<BadgeEntry> inventory;
  final List<String> equipped, fresh;
  final List<BadgeEvent> events, missions;
  final int xp, rank, seasonXp, seasonRank, dailyXpLimit;
  final int level, streak, seasonEnd;
  final double multiplier;
  final List<int> thresholds;
  final List<BadgeRankHistory> history, seasonHistory;
}
