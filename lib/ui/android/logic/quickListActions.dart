import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/bookmarks.dart';
import 'package:kumaanime/core/data/secureStorage.dart';
import 'package:kumaanime/core/database/anilist/mutations.dart';
import 'package:kumaanime/core/database/anilist/types.dart';

enum QuickListResult { added, alreadyPresent, failed }

Future<QuickListResult> addToPlanned(
  int id,
  String title,
  String cover, {
  int? totalEpisodes,
}) async {
  try {
    final token = await getSecureVal(SecureStorageKey.anilistToken);
    final added = token == null
        ? await addLocalBookmark(id, title, cover, totalEpisodes: totalEpisodes)
        : await AnilistMutations().addToPlanning(id, token);
    if (added && token != null) watchlistRevision.value++;
    return added ? QuickListResult.added : QuickListResult.alreadyPresent;
  } catch (_) {
    return QuickListResult.failed;
  }
}

Future<List<UserAnimeListItem>> localBookmarks() async {
  try {
    final box = await Hive.openBox(HiveBox.kumaanime.boxName);
    final List<dynamic> bookmarks = List.castFrom(box.get('bookmarks') ?? []);
    return bookmarks.reversed
        .map(
          (e) => UserAnimeListItem(
            id: e['id'],
            title: {'title': e['title']},
            coverImage: e['imageUrl'],
            watchProgress: 0,
            rating: null,
            episodes: e['totalEpisodes'],
          ),
        )
        .toList();
  } catch (_) {
    return [];
  }
}
