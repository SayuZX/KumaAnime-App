import '../domain/badge_models.dart';

const badgeRarities = [
  'common', 'uncommon', 'rare', 'epic', 'legendary', 'mythic', 'exclusive', 'limited',
];

enum BadgeOrder { catalog, name, newest, rarity, progress }

enum BadgeCategory {
  all, event, achievements, rank, special, equipped, unlocked, locked, premium,
  exclusive, limited, social, entertainment, music, world, seasonal, hidden;

  bool matches(BadgeEntry badge, List<String> equippedIds) => switch (this) {
    all => true,
    event => badge.group == 'event',
    special => badge.group == 'profile' || badge.group == 'premium' || badge.group == 'special',
    equipped => equippedIds.contains(badge.id),
    unlocked => badge.owned,
    locked => !badge.owned,
    premium => badge.id == 'nova_profile_premium' || badge.group == 'premium',
    exclusive => badge.exclusive || badge.rarity == 'exclusive',
    limited => badge.limited || badge.rarity == 'limited',
    achievements => const {
      'achievement', 'achievements', 'screen', 'entertainment', 'nchat', 'social', 'music', 'world',
    }.contains(badge.group),
    rank => badge.group == 'rank',
    social => badge.group == 'nchat' || badge.group == 'social' || const {
      'nova_break_the_ice', 'nova_a_familiar_voice', 'nova_stronger_together',
    }.contains(badge.id),
    entertainment => badge.group == 'screen' || badge.group == 'entertainment' || const {
      'nova_episode_explorer', 'nova_double_feature', 'nova_page_turner',
    }.contains(badge.id),
    music => badge.group == 'music' || badge.id == 'nova_on_repeat',
    world => badge.group == 'world' || badge.id == 'nova_new_horizon',
    seasonal => badge.seasonal,
    hidden => badge.hidden,
  };
}

List<BadgeEntry> queryBadges(
  List<BadgeEntry> inventory, {
  required String locale,
  required List<String> equipped,
  BadgeCategory category = BadgeCategory.all,
  String rarity = '',
  String search = '',
  BadgeOrder order = BadgeOrder.catalog,
  bool Function(BadgeEntry entry, String text)? matchOccasion,
}) {
  final text = search.trim().toLowerCase();
  if (text.isEmpty && rarity.isEmpty && category == BadgeCategory.all && order == BadgeOrder.catalog) {
    return inventory;
  }
  final matches = inventory.where((entry) =>
      category.matches(entry, equipped) &&
      (rarity.isEmpty || entry.rarity == rarity) &&
      (text.isEmpty || entry.name(locale).toLowerCase().contains(text) ||
        entry.requirement(locale).toLowerCase().contains(text) ||
        (entry.group == 'event' && matchOccasion?.call(entry, text) == true))).toList();
  if (order == BadgeOrder.catalog) {
    if (category == BadgeCategory.equipped) {
      matches.sort((a, b) => equipped.indexOf(a.id).compareTo(equipped.indexOf(b.id)));
    }
    return matches;
  }
  double progress(BadgeEntry entry) => entry.owned ? -1 : entry.target > 0 ? entry.progress / entry.target : 0;
  matches.sort((a, b) {
    final comparison = switch (order) {
      BadgeOrder.newest => (b.obtainedAt ?? 0).compareTo(a.obtainedAt ?? 0),
      BadgeOrder.rarity => badgeRarities.indexOf(b.rarity).compareTo(badgeRarities.indexOf(a.rarity)),
      BadgeOrder.progress => progress(b).compareTo(progress(a)),
      BadgeOrder.name || BadgeOrder.catalog => 0,
    };
    if (comparison != 0) return comparison;
    final name = a.name(locale).toLowerCase().compareTo(b.name(locale).toLowerCase());
    return name == 0 ? a.id.compareTo(b.id) : name;
  });
  return matches;
}
