import 'package:kumaanime/features/nchat/quests/period.dart';
import 'package:kumaanime/features/nchat/quests/quest_repository.dart'
    show localizedQuestText;
import 'package:kumaanime/l10n/generated/app_localizations.dart';

typedef _Data = Map<String, dynamic>;

enum NovaRank {
  bronze('Bronze'),
  silver('Silver'),
  gold('Gold'),
  platinum('Platinum'),
  diamond('Diamond'),
  master('Master'),
  grandmaster('Grandmaster'),
  celestial('Celestial'),
  legend('Nova Legend');

  const NovaRank(this.title);
  final String title;

  static NovaRank parse(Object? value) {
    if (value is! int || value < 0 || value >= values.length) {
      throw const FormatException('invalid_rank');
    }
    return values[value];
  }
}

enum ProgressRarity { common, uncommon, rare, epic, legendary, mythic }

class ProgressReward {
  ProgressReward(_Data data)
    : xp = data['xp'] as int,
      orbs = data['orbs'] as int,
      badge = data['badge'] as String,
      cosmetic = data['cosmetic'] as String,
      slot = data['slot'] as String;

  final int xp, orbs;
  final String badge, cosmetic, slot;
  bool get empty => xp == 0 && orbs == 0 && badge.isEmpty && cosmetic.isEmpty;
}

class ProgressItem {
  ProgressItem(_Data data)
    : id = data['id'] as String,
      key = data['key'] as String,
      category = data['category'] as String,
      period = data['period'] as String,
      progress = data['progress'] as int,
      target = data['target'] as int,
      unlockedAt = data['unlockedAt'] as int,
      resetAt = data['resetAt'] as int,
      completed = data['completed'] as bool,
      claimed = data['claimed'] as bool,
      claimable = data['claimable'] as bool,
      rank = data['category'] == 'rank' ? NovaRank.parse(data['rank']) : null,
      reward = ProgressReward(data['reward'] as _Data),
      rarity = ProgressRarity.values.byName(data['rarity'] as String),
      _text = data {
    if (id.isEmpty ||
        target < 0 ||
        progress < 0 ||
        (claimable && (!completed || claimed || key.isEmpty || reward.empty))) {
      throw const FormatException('invalid_progress_item');
    }
  }

  final String id, key, category, period;
  final int progress, target, unlockedAt, resetAt;
  final bool completed, claimed, claimable;
  final NovaRank? rank;
  final ProgressReward reward;
  final ProgressRarity rarity;
  final _Data _text;
  String title(AppLocalizations loc) => localizedQuestText(loc, _text, 'title');
  String description(AppLocalizations loc) =>
      localizedQuestText(loc, _text, 'description');
}

typedef RankPromotion = ({NovaRank rank, int xp, int at, String seasonId});
typedef RewardClaim = ({
  String id,
  String key,
  String title,
  String titleId,
  int at,
  ProgressReward reward,
});

typedef RewardPage = ({List<RewardClaim> claims, bool more});

RewardPage readRewardPage(Map<String, dynamic> data) {
  final claims = [
    for (final row in (data['claims'] as List).cast<_Data>())
      (
        id: row['id'] as String,
        key: row['key'] as String,
        title: row['title'] as String,
        titleId: row['titleId'] as String,
        at: row['at'] as int,
        reward: ProgressReward(row['reward'] as _Data),
      ),
  ];
  final more = data['claimsMore'] as bool;
  if (claims.isEmpty && more)
    throw const FormatException('invalid_claim_cursor');
  return (claims: claims, more: more);
}

class ProgressState {
  ProgressState(_Data data)
    : uid = data['uid'] as String,
      clock = ServerClock(data['now'] as int),
      resetAt = data['resetAt'] as int,
      memberDays = data['memberDays'] as int,
      xp = data['xp'] as int,
      level = data['level'] as int,
      levelStart = data['levelStartXp'] as int,
      levelEnd = data['nextLevelXp'] as int,
      rank = NovaRank.parse(data['rank']),
      seasonId = data['seasonId'] as String,
      seasonEnd = data['seasonEnd'] as int,
      seasonXp = data['seasonXp'] as int,
      seasonRank = NovaRank.parse(data['seasonRank']),
      streak = data['streak'] as int,
      privacy = data['privacy'] as String,
      balance = data['balance'] as int,
      recommended = data['recommended'] as String,
      pinned = List<String>.from(data['pinned'] as List),
      badges = List<String>.from(data['badges'] as List),
      fresh = List<String>.from(data['fresh'] as List),
      achievements = _items(data['achievements']),
      missions = _items(data['missions']),
      ranks = _items(data['ranks']),
      history = [
        for (final row in (data['history'] as List).cast<_Data>())
          (
            rank: NovaRank.parse(row['rank']),
            xp: row['xp'] as int,
            at: row['at'] as int,
            seasonId: row['seasonId'] as String,
          ),
      ],
      rewards = readRewardPage(data),
      report = {
        for (final entry in (data['report'] as _Data).entries)
          entry.key: Map<String, int>.from(entry.value as Map),
      } {
    if (uid.isEmpty ||
        resetAt <= clock.now ||
        levelEnd <= levelStart ||
        xp < levelStart ||
        xp > levelEnd ||
        pinned.length > maxPins ||
        pinned.toSet().length != pinned.length ||
        showcase.length != pinned.length) {
      throw const FormatException('invalid_progress_state');
    }
  }

  static const maxPins = 3;
  static const visibility = ['everyone', 'friends', 'nobody'];
  static List<ProgressItem> _items(Object? raw) =>
      (raw as List).cast<_Data>().map(ProgressItem.new).toList(growable: false);

  final String uid, seasonId, privacy, recommended;
  final ServerClock clock;
  final int resetAt, memberDays, xp, level, levelStart, levelEnd;
  final int seasonEnd, seasonXp, streak, balance;
  final NovaRank rank, seasonRank;
  final List<String> pinned, badges, fresh;
  final List<ProgressItem> achievements, missions, ranks;
  final List<RankPromotion> history;
  final RewardPage rewards;
  final Map<String, Map<String, int>> report;

  late final showcase = [
    for (final id in pinned)
      if (achievement(id) case final item? when item.completed) item,
  ];
  ProgressItem? achievement(String id) =>
      achievements.where((item) => item.id == id).firstOrNull;
  ProgressItem? itemByKey(String key) => achievements
      .followedBy(missions)
      .followedBy(ranks)
      .where((item) => item.key == key)
      .firstOrNull;
  ProgressItem? get promotion =>
      ranks.where((item) => !item.completed).firstOrNull;
}
