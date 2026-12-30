import 'dart:async';

import 'package:kumaanime/features/progression/progress_state.dart';
import 'package:kumaanime/features/progression/progression_repository.dart';

final stamp = DateTime.utc(2026, 11, 23, 14).millisecondsSinceEpoch;
const categories = [
  'start',
  'anime',
  'movie',
  'manga',
  'music',
  'social',
  'community',
  'clan',
  'world',
  'event',
  'seasonal',
  'hidden',
];

Map<String, dynamic> progressItem(
  String id, {
  String? category,
  int? tier,
  bool mission = false,
  bool completed = false,
  bool claimed = false,
}) => {
  'id': id,
  'key': tier == null ? '${mission ? 'mission' : 'achievement'}_${id}_0' : id,
  'category': category ?? id,
  if (tier != null) 'rank': tier,
  'period': mission ? 'weekly' : 'all',
  'title': tier != null
      ? NovaRank.values[tier].title
      : switch (id) {
          'anime' => 'Beyond the opening',
          'music' => 'Deep cuts',
          'start' => 'First light',
          'movie' => 'After the credits',
          'manga' => 'Page turner',
          _ => 'Starlight',
        },
  'titleId': tier != null
      ? NovaRank.values[tier].title
      : switch (id) {
          'anime' => 'Lewati intro',
          'start' => 'Cahaya pertama',
          _ => 'Cahaya bintang',
        },
  'description': tier != null
      ? 'Reach this tier with lifetime XP.'
      : 'Watch ten episodes from your library.',
  'descriptionId': tier != null
      ? 'Kumpulkan XP untuk naik pangkat.'
      : 'Tonton sepuluh episode dari koleksimu.',
  'reward': {'xp': 35, 'orbs': 1, 'slot': '', 'cosmetic': '', 'badge': id},
  'target': tier == null
      ? 10
      : [0, 100, 400, 900, 1600, 2500, 4900, 8100, 14400][tier],
  'progress': tier != null
      ? 2310
      : completed
      ? 10
      : 8,
  'completed': completed,
  'claimed': claimed,
  'claimable': completed && !claimed,
  'unlockedAt': completed ? stamp - 60000 : 0,
  'resetAt': mission ? stamp + 86400000 : 0,
  'rarity': ProgressRarity
      .values[(tier ?? categories.indexOf(id).abs()) %
          ProgressRarity.values.length]
      .name,
};

Map<String, dynamic> progressData({
  String uid = 'rose',
  List<String> pinned = const ['start'],
  bool claimed = false,
  String privacy = 'friends',
}) => {
  'uid': uid,
  'now': stamp,
  'resetAt': stamp + 3600000,
  'memberDays': 98,
  'xp': 2310,
  'level': 5,
  'levelStartXp': 1600,
  'nextLevelXp': 2500,
  'rank': 4,
  'seasonId': 'nova-41',
  'seasonEnd': stamp + 86400000 * 12,
  'seasonXp': 460,
  'seasonRank': 2,
  'streak': 7,
  'privacy': privacy,
  'balance': 90,
  'recommended': 'anime',
  'pinned': pinned,
  'badges': ['start'],
  'fresh': [],
  'achievements': [
    for (final id in categories)
      progressItem(
        id,
        completed: !{'anime', 'music', 'hidden'}.contains(id),
        claimed: claimed && id == 'start',
      ),
  ],
  'missions': [progressItem('seasonal', mission: true, completed: true)],
  'ranks': [
    for (var i = 0; i < NovaRank.values.length; i++)
      progressItem(
        'rank_$i',
        category: 'rank',
        tier: i,
        completed: i <= 4,
        claimed: i < 4,
      ),
  ],
  'history': [
    {'rank': 4, 'xp': 1600, 'at': stamp, 'seasonId': 'nova-41'},
  ],
  'claimsMore': false,
  'claims': [
    {
      'id': 'start',
      'key': 'achievement_start_0',
      'at': stamp,
      'title': 'First light',
      'titleId': 'Cahaya pertama',
      'reward': progressItem('start')['reward'],
    },
  ],
  'report': {
    'weekly': {'xp': 214, 'watch': 3},
    'all': {'xp': 2310, 'watch': 93},
  },
};

class TestProgressRepository extends ProgressionRepository {
  TestProgressRepository([String owner = 'rose']) : super(owner);
  final updates = StreamController<Object?>.broadcast();
  final calls = <String>[];
  Future<ProgressState> Function()? onLoad;
  Future<ProgressState> Function()? onClaim;
  Future<RewardPage> Function(RewardClaim)? onMore;
  Map<String, dynamic> data = progressData();

  @override
  Stream<Object?> revisions() => updates.stream;
  @override
  Stream<Object?> profileRevisions() => updates.stream;
  @override
  Future<RewardPage> history(RewardClaim before) => onMore!(before);
  @override
  Future<ProgressState> load({String? uid}) async {
    calls.add('state');
    return onLoad?.call() ?? ProgressState(data);
  }

  @override
  Future<ProgressState> claim(String key) async {
    calls.add('claim:$key');
    data = progressData(claimed: true);
    return onClaim?.call() ?? ProgressState(data);
  }

  @override
  Future<ProgressState> showcase(List<String> pinned, String privacy) async {
    calls.add('showcase:$privacy:${pinned.join(',')}');
    data = progressData(pinned: pinned, privacy: privacy);
    return ProgressState(data);
  }
}
