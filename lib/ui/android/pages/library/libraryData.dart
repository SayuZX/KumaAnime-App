import 'package:kumaanime/core/anime/downloader/types.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/downloadHistory.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/ui/android/logic/quickListActions.dart';

Future<List<UserAnimeListItem>> loadWatchlist(String? userName) async {
  if (userName == null) return localBookmarks();
  final lists = await AnilistQueries().getUserAnimeList(
    userName,
    status: MediaStatus.PLANNING,
  );
  return lists.isEmpty ? [] : lists.first.list.reversed.toList(growable: false);
}

List<DownloadHistoryItem> completedLibraryDownloads() =>
    DownloadHistory.getDownloadHistory()
      ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
