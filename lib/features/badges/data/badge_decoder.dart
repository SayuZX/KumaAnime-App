import 'package:kumaanime/features/seasonal/services/badge_reward_service.dart';

import '../domain/badge_models.dart';
import 'badge_registry.dart';

const _invalid = FormatException('invalid_badge_state');
const _rarities = {
  'common', 'uncommon', 'rare', 'epic', 'legendary', 'mythic', 'exclusive', 'limited',
};

int _count(Object? value) {
  if (value is! int || value < 0) throw _invalid;
  return value;
}

int? _date(Object? value) {
  if (value == null || value == 0) return null;
  if (_count(value) > 8640000000000000) throw _invalid;
  return value as int;
}

int _rank(Object? value) {
  if (_count(value) >= BadgeRegistry.rankIds.length) throw _invalid;
  return value as int;
}

List<BadgeRankHistory> _history(List items) => List.unmodifiable([
  for (final item in items)
    (
      rank: _rank(item['rank']),
      at: _date(item['at']) ?? 0,
      xp: _count(item['xp']),
      seasonId: item['seasonId'] as String,
    ),
]);

List<String> _ids(List items, Map<String, BadgeEntry> catalog, {
  bool owned = false,
  bool historical = false,
}) {
  final unique = <String>{};
  for (final value in items) {
    final id = BadgeRegistry.canonicalId(value as String);
    final badge = catalog[id];
    // A retired CDN reward may still appear on a historical receipt.
    if (historical && badge == null) continue;
    if (badge == null || (owned && !badge.owned) || !unique.add(id)) {
      throw _invalid;
    }
  }
  return List.unmodifiable(unique);
}

Map<String, BadgeEntry> _inventory(List items, Map<String, BadgeEntry> catalog, Object? seasonal) {
  if (items.length != catalog.length) throw _invalid;
  final result = <String, BadgeEntry>{};
  for (final row in items) {
    final id = BadgeRegistry.canonicalId(row['id'] as String);
    final badge = catalog[id];
    if (badge == null || result.containsKey(id)) throw _invalid;
    final requirement = row['requirement'] as Map;
    final rarity = row['rarity'] as String;
    if (!_rarities.contains(rarity)) throw _invalid;
    result[id] = BadgeEntry(
      id: id,
      nameEn: badge.nameEn,
      nameId: badge.nameId,
      asset: badge.asset,
      group: badge.group,
      requirementId: requirement['id'] as String,
      requirementEn: requirement['en'] as String,
      rarity: rarity,
      source: row['source'] as String,
      owned: row['owned'] as bool,
      hidden: row['hidden'] as bool,
      limited: row['limited'] as bool,
      seasonal: row['seasonal'] as bool,
      exclusive: row['exclusive'] as bool,
      progress: _count(row['progress']),
      target: _count(row['target']),
      obtainedAt: _date(row['obtainedAt']),
      eventId: row['eventId'] as String?,
    );
  }
  for (final badge in BadgeRewardService.owned(seasonal)) {
    result[badge.id] = badge;
  }
  return Map.unmodifiable(result);
}

List<BadgeEvent> _events(List items, Map<String, BadgeEntry> catalog) {
  final events = <BadgeEvent>[];
  final keys = <String>{};
  for (final row in items) {
    final key = row['key'] as String;
    final banner = row['banner'] as String;
    if (!keys.add(key) ||
        (!BadgeRegistry.validCdnAsset(banner) &&
            !catalog.values.any((entry) => entry.asset == banner))) {
      throw _invalid;
    }
    final title = row['title'] as Map;
    final description = row['description'] as Map;
    events.add(BadgeEvent(
      id: row['id'] as String,
      key: key,
      kind: row['kind'] as String,
      titleId: title['id'] as String,
      titleEn: title['en'] as String,
      descriptionId: description['id'] as String,
      descriptionEn: description['en'] as String,
      banner: banner,
      start: _date(row['start']) ?? 0,
      end: _date(row['end']) ?? 0,
      target: _count(row['target']),
      progress: _count(row['progress']),
      eligible: row['eligible'] as bool,
      claimedAt: _date(row['claimedAt']),
      xp: _count(row['xp']),
      badgeIds: _ids(row['badgeIds'] as List, catalog),
      history: List.unmodifiable([
        for (final receipt in row['history'] as List)
          (
            at: _date(receipt['at']) ?? 0,
            xp: _count(receipt['xp']),
            badgeIds: _ids(receipt['badgeIds'] as List, catalog, historical: true),
          ),
      ]),
    ));
  }
  return List.unmodifiable(events);
}

BadgeSnapshot decodeBadges(
  BadgeRegistry registry,
  String owner,
  Map<String, dynamic> data, {
  bool cached = false,
}) {
  try {
    if (data['uid'] != owner) throw _invalid;
    final catalog = registry.withExtras(data['extras'] as List);
    final inventory = _inventory(data['inventory'] as List, catalog, data['seasonal']);
    final equipped = _ids(data['equipped'] as List, inventory, owned: true);
    final thresholds = List<int>.unmodifiable(data['thresholds'] as List);
    if (equipped.length > BadgeRegistry.maxFeaturedBadges ||
        thresholds.length != BadgeRegistry.rankIds.length ||
        thresholds.first != 0) {
      throw _invalid;
    }
    for (var i = 1; i < thresholds.length; i++) {
      if (thresholds[i] <= thresholds[i - 1]) throw _invalid;
    }
    final snapshot = BadgeSnapshot(
      uid: owner,
      now: _date(data['now']) ?? (throw _invalid),
      byId: inventory,
      equipped: equipped,
      fresh: cached ? const [] : _ids(data['fresh'] as List, inventory, owned: true),
      events: _events(data['events'] as List, catalog),
      missions: _events(data['missions'] as List, catalog),
      xp: _count(data['xp']),
      rank: _rank(data['rank']),
      seasonXp: _count(data['seasonXp']),
      seasonRank: _rank(data['seasonRank']),
      level: _count(data['level'] ?? 0),
      streak: _count(data['streak'] ?? 0),
      seasonEnd: _date(data['seasonEnd']) ?? 0,
      thresholds: thresholds,
      history: _history(data['history'] as List),
      seasonHistory: _history(data['seasonHistory'] as List),
      multiplier: (data['multiplier'] as num).toDouble(),
      dailyXpLimit: _count(data['dailyXpLimit']),
    );
    registry.publish(catalog);
    return snapshot;
  } on TypeError {
    throw _invalid;
  } on NoSuchMethodError {
    throw _invalid;
  }
}
