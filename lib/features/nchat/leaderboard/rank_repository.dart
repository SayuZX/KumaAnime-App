import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/referralModels.dart';
import 'package:kumaanime/features/progression/progress_state.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

import '../quests/period.dart';

typedef RankQuery = ({
  String kind,
  String period,
  String scope,
  String metric,
  String search,
});

Map<String, String> rankMetrics(
  AppLocalizations loc,
  String kind,
  String period,
) => {
  'score': loc.novaRankScore,
  if (kind != 'community') ...{
    'level': period == 'all' ? loc.novaRankLevel : loc.novaRankLevelGain,
    'xp': loc.novaRankXp,
    'quests': loc.novaRankQuests,
  },
  if (kind == 'user') ...{
    'achievements': loc.novaRankAchievements,
    'world': loc.novaRankWorld,
    'episodes': loc.novaRankEpisodes,
    if (period == 'all') 'seniority': loc.rankingSeniority,
  },
  if (kind == 'clan') 'activity': loc.rankingActivity,
  if (kind == 'community') ...{
    'active': loc.novaRankActive,
    'engagement': loc.novaRankEngagement,
    'events': loc.novaRankEvents,
    'growth': loc.novaRankGrowth,
  },
  'contribution': loc.novaRankContribution,
};

class RankEntry {
  RankEntry(Map<String, dynamic> data)
    : id = MonetizationRead.str(data['id']),
      name = data['name'] as String,
      position = data['position'] as int,
      movement = data['movement'] as int?,
      value = data['value'] as int,
      avatarVisible = data['avatarVisible'] == true,
      avatar = data['avatarVisible'] == false
          ? ''
          : MonetizationRead.str(data['avatar']),
      frame = data['avatarVisible'] == false
          ? ''
          : MonetizationRead.str(data['frame']),
      decoration = data['avatarVisible'] == false
          ? ''
          : MonetizationRead.str(data['decoration']),
      rank = data['rank'] == null ? null : NovaRank.parse(data['rank']),
      handle = MonetizationRead.str(data['handle']),
      mine = data['mine'] == true,
      verified = data['verified'] == true,
      role = MonetizationRead.str(data['role']),
      level = MonetizationRead.nonNeg(data['level']),
      clanTag = MonetizationRead.str(data['clanTag']),
      badge = MonetizationRead.str(data['badge']);

  final String id,
      name,
      avatar,
      frame,
      decoration,
      handle,
      role,
      clanTag,
      badge;
  final NovaRank? rank;
  final bool mine, verified, avatarVisible;
  final int position, value, level;
  final int? movement;
}

class RankPage {
  RankPage(Map<String, dynamic> data)
    : rows = (data['rows'] as List)
          .map((row) => RankEntry(MonetizationRead.map(row)))
          .toList(),
      personal = data['personal'] == null
          ? null
          : RankEntry(MonetizationRead.map(data['personal'])),
      next = data['next'] as int?,
      rewards = MonetizationRead.list(data['rewards'])
          .map(MonetizationRead.map)
          .toList(),
      region = MonetizationRead.str(data['region']),
      revision = MonetizationRead.str(data['revision']),
      weights = {
        for (final entry in MonetizationRead.map(data['weights']).entries)
          if (entry.value is int && entry.value > 0)
            entry.key: entry.value as int,
      },
      clock = ServerClock(data['now'] as int),
      resetAt = data['resetAt'] as int;

  final List<RankEntry> rows;
  final RankEntry? personal;
  final List<Map<String, dynamic>> rewards;
  final String region, revision;
  final Map<String, int> weights;
  final int? next;
  final int resetAt;
  final ServerClock clock;

  bool canAppend(RankPage other) =>
      resetAt == other.resetAt && revision == other.revision;
}

class RankRepository {
  const RankRepository(this.owner);
  final String owner;

  Stream<NovaSnapshot> revisions(String kind) => NovaStore.instance
      .doc('nchat_meta/rank_$kind')
      .snapshots(serverOnly: true)
      .skip(1);

  Future<RankPage> load(RankQuery query, int offset) async {
    final result = await novaMemberCall(
      'novaLeaderboard',
      const Duration(seconds: 20),
      {
        'owner': owner,
        'kind': query.kind,
        'period': query.period,
        'metric': query.metric,
        'scope': query.scope,
        'query': query.search,
        'offset': offset,
      },
    );
    try {
      final page = RankPage(result);
      if (page.rows.any((row) => row.id.isEmpty || row.position < 1) ||
          page.next != null &&
              (page.rows.isEmpty || page.next != offset + page.rows.length)) {
        throw const NovaMemberException('internal', 'invalid_response');
      }
      return page;
    } on TypeError {
      throw const NovaMemberException('internal', 'invalid_response');
    } on FormatException {
      throw const NovaMemberException('internal', 'invalid_response');
    }
  }
}
