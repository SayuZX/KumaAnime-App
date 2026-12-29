import 'dart:convert';
import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';
import 'package:kumaanime/core/database/jikan/jikan.dart';

const String origin = 'lib/ui/pages/terbaru.dart';

enum UpdatesKind { episodes, newAnime, newManga }

class UpdateItem {
  final int id;
  final String title;
  final String cover;
  final double? rating;
  final int? episode;
  final int? airingAt;
  final bool isManga;

  const UpdateItem({
    required this.id,
    required this.title,
    required this.cover,
    this.rating,
    this.episode,
    this.airingAt,
    this.isManga = false,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'cover': cover,
        'rating': rating,
        'episode': episode,
        'airingAt': airingAt,
        'isManga': isManga,
      };

  factory UpdateItem.fromMap(Map<String, dynamic> m) => UpdateItem(
        id: m['id'] ?? 0,
        title: m['title'] ?? '',
        cover: m['cover'] ?? '',
        rating: (m['rating'] as num?)?.toDouble(),
        episode: m['episode'],
        airingAt: m['airingAt'],
        isManga: m['isManga'] == true,
      );
}

class UpdatesPage {
  final List<UpdateItem> items;
  final bool hasNextPage;

  const UpdatesPage({required this.items, required this.hasNextPage});
}

class UpdatesRepository {
  static String _cacheKey(UpdatesKind kind) {
    switch (kind) {
      case UpdatesKind.episodes:
        return 'terbaru_cache_episodes';
      case UpdatesKind.newAnime:
        return 'terbaru_cache_new_anime';
      case UpdatesKind.newManga:
        return 'terbaru_cache_new_manga';
    }
  }

  static Future<bool> isOnline() async {
    try {
      final result = await InternetAddress.lookup('google.com');
      return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
    } on SocketException catch (_) {
      return false;
    }
  }

  static String _query(UpdatesKind kind, int page, int limit) {
    switch (kind) {
      case UpdatesKind.episodes:
        final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        return '''
        query {
          Page(page: $page, perPage: $limit) {
            pageInfo { hasNextPage }
            airingSchedules(sort: TIME_DESC, airingAt_lesser: $now) {
              episode
              airingAt
              media { id title { english romaji native } coverImage { large } averageScore }
            }
          }
        }''';
      case UpdatesKind.newAnime:
        return '''
        query {
          Page(page: $page, perPage: $limit) {
            pageInfo { hasNextPage }
            media(sort: ID_DESC, type: ANIME, isAdult: false) {
              id title { english romaji native } coverImage { large } averageScore
            }
          }
        }''';
      case UpdatesKind.newManga:
        return '''
        query {
          Page(page: $page, perPage: $limit) {
            pageInfo { hasNextPage }
            media(sort: UPDATED_AT_DESC, type: MANGA, isAdult: false) {
              id title { english romaji native } coverImage { large } averageScore
            }
          }
        }''';
    }
  }

  static UpdateItem mapItem(Map<String, dynamic> raw, UpdatesKind kind) {
    final isEpisode = kind == UpdatesKind.episodes;
    final media = isEpisode ? (raw['media'] as Map<String, dynamic>? ?? {}) : raw;
    final titleInfo = media['title'] as Map<String, dynamic>? ?? {};
    final title = titleInfo['english'] ?? titleInfo['romaji'] ?? titleInfo['native'] ?? '';
    return UpdateItem(
      id: media['id'] as int? ?? 0,
      title: title,
      cover: media['coverImage']?['large'] ?? '',
      rating: media['averageScore'] != null ? (media['averageScore'] as num).toDouble() / 10.0 : null,
      episode: isEpisode ? raw['episode'] as int? : null,
      airingAt: isEpisode ? raw['airingAt'] as int? : null,
      isManga: kind == UpdatesKind.newManga,
    );
  }

  Future<UpdatesPage> fetch(UpdatesKind kind, int page, {int limit = 20}) async {
    late final dynamic raw;
    try {
      raw = await Anilist().fetchQuery(_query(kind, page, limit), null);
    } on AnilistApiException {
      final jikanPage = await Jikan().updates(kind, page);
      if (page == 1) await _write(kind, jikanPage.items);
      return jikanPage;
    }
    if (raw == null || raw['Page'] == null) throw Exception("Invalid API response");
    final pageData = raw['Page'] as Map<String, dynamic>;
    final hasNext = pageData['pageInfo']?['hasNextPage'] ?? false;
    final List<dynamic> list =
        kind == UpdatesKind.episodes ? (pageData['airingSchedules'] ?? []) : (pageData['media'] ?? []);
    final items = list.map((e) => mapItem(Map<String, dynamic>.from(e), kind)).toList();
    if (page == 1) await _write(kind, items);
    return UpdatesPage(items: items, hasNextPage: hasNext);
  }

  Future<void> _write(UpdatesKind kind, List<UpdateItem> items) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      await box.put(_cacheKey(kind), jsonEncode(items.map((e) => e.toMap()).toList()));
    } catch (_) {}
  }

  Future<List<UpdateItem>?> cached(UpdatesKind kind) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      final String? cachedStr = box.get(_cacheKey(kind));
      if (cachedStr == null || cachedStr.isEmpty) return null;
      final List<dynamic> list = jsonDecode(cachedStr);
      return list.map((e) {
        final m = Map<String, dynamic>.from(e);
        if (m.containsKey('badgeText') || m.containsKey('subText')) {
          return UpdateItem(
            id: m['id'] ?? 0,
            title: m['title'] ?? '',
            cover: m['cover'] ?? '',
            rating: (m['rating'] as num?)?.toDouble(),
            isManga: kind == UpdatesKind.newManga,
          );
        }
        return UpdateItem.fromMap(m);
      }).toList();
    } catch (_) {
      return null;
    }
  }
}
