import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/types.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';

class HomeFeedRepository {
  static const _plannedLimit = 25;
  static const _trendingLimit = 20;

  final _api = Anilist();
  final _queries = AnilistQueries();
  late final _fallback = OtakuDesu();

  Future<List<HomePageList>> planned(String name) async {
    final lists = await _queries.getUserAnimeList(
      name,
      status: MediaStatus.PLANNING,
    );
    return lists.isEmpty ? [] : _cards(lists.first.list.take(_plannedLimit));
  }

  List<HomePageList> _cards(Iterable<UserAnimeListItem> items) => [
    for (final item in items)
      HomePageList(
        coverImage: item.coverImage,
        id: item.id,
        rating: item.rating,
        title: item.title,
        totalEpisodes: item.episodes,
      ),
  ];

  Future<List<HomePageList>> airing() async => [
    for (final item in await _api.getCurrentlyAiringAnime())
      HomePageList(
        coverImage: item.cover,
        id: item.id,
        rating: item.rating,
        title: item.title,
        totalEpisodes: item.episodes,
      ),
  ];

  Future<List<TrendingResult>> trending() async {
    final list = await _api.getTrending();
    return list.length > _trendingLimit
        ? list.sublist(0, _trendingLimit)
        : list;
  }

  Future<List<RecentlyUpdatedResult>> updates() async {
    final ids = <int>{};
    return [
      for (final item in await _api.recentlyUpdated())
        if (ids.add(item.id)) item,
    ];
  }

  Future<List<AnilistRecommendations>> recommendations() =>
      _queries.getRecommendedAnimes();

  Future<List<SubIndoAnime>> fallback() async =>
      (await _fallback.getOngoing()).items;
}
