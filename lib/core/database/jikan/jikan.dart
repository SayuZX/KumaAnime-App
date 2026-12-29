import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/utils.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/ui/android/logic/updatesRepository.dart';

class Jikan {
  static const String _base = "https://api.jikan.moe/v4";

  static Future<dynamic> _get(String path, {int attempt = 0}) async {
    final res = await http.get(Uri.parse("$_base$path"));
    final retryable = res.statusCode == 429 || res.statusCode >= 500;
    if (retryable && attempt < 3) {
      await Future.delayed(Duration(milliseconds: 900 * (attempt + 1)));
      return _get(path, attempt: attempt + 1);
    }
    if (res.statusCode != 200) {
      throw Exception("JIKAN-FETCH $path failed (${res.statusCode})");
    }
    return jsonDecode(res.body);
  }

  static String _cover(Map<String, dynamic>? images) {
    final jpg = images?['jpg'] as Map<String, dynamic>?;
    final webp = images?['webp'] as Map<String, dynamic>?;
    return (jpg?['large_image_url'] ?? jpg?['image_url'] ?? webp?['large_image_url'] ?? webp?['image_url'] ?? '')
        .toString();
  }

  static Map<String, String?> _title(Map<String, dynamic> m) {
    final english = m['title_english'] as String?;
    final romaji = (m['title'] ?? m['title_english']) as String?;
    final native = m['title_japanese'] as String?;
    return {'english': english, 'romaji': romaji, 'native': native};
  }

  static List<String> _names(dynamic list) {
    if (list is! List) return [];
    return list.map((e) => (e is Map ? e['name'] : e).toString()).where((s) => s.isNotEmpty).toList();
  }

  static double? _score10(dynamic score) {
    if (score is num) return score.toDouble();
    return null;
  }

  static int? _score100(dynamic score) {
    if (score is num) return (score * 10).round();
    return null;
  }

  Future<List<TrendingResult>> getTrending() async {
    final data = await _get("/top/anime?filter=airing&limit=24");
    final list = (data['data'] as List?) ?? [];
    return list.map<TrendingResult>((raw) {
      final m = raw as Map<String, dynamic>;
      return TrendingResult(
        id: m['mal_id'] ?? 0,
        banner: null,
        cover: _cover(m['images'] as Map<String, dynamic>?),
        genres: _names(m['genres']),
        rating: _score100(m['score']),
        title: _title(m),
      );
    }).toList();
  }

  Future<List<CurrentlyAiringResult>> getCurrentlyAiringAnime() async {
    final data = await _get("/seasons/now?limit=25");
    final list = (data['data'] as List?) ?? [];
    return list.map<CurrentlyAiringResult>((raw) {
      final m = raw as Map<String, dynamic>;
      return CurrentlyAiringResult(
        cover: _cover(m['images'] as Map<String, dynamic>?),
        id: m['mal_id'] ?? 0,
        status: (m['status'] ?? '').toString(),
        rating: _score10(m['score']),
        title: _title(m),
        episodes: m['episodes'] is int ? m['episodes'] as int : null,
      );
    }).toList();
  }

  Future<List<AnilistRecommendations>> getRecommendedAnimes() async {
    final data = await _get("/top/anime?filter=bypopularity&limit=25");
    final list = (data['data'] as List?) ?? [];
    return list.map<AnilistRecommendations>((raw) {
      final m = raw as Map<String, dynamic>;
      return AnilistRecommendations(
        cover: _cover(m['images'] as Map<String, dynamic>?),
        id: m['mal_id'] ?? 0,
        title: _title(m),
        rating: _score10(m['score']),
      );
    }).toList();
  }

  Future<List<RecentlyUpdatedResult>> recentlyUpdated() async {
    final data = await _get("/seasons/now?limit=25");
    final list = (data['data'] as List?) ?? [];
    return list.map<RecentlyUpdatedResult>((raw) {
      final m = raw as Map<String, dynamic>;
      return RecentlyUpdatedResult(
        episode: 0,
        title: _title(m),
        id: m['mal_id'] ?? 0,
        type: (m['type'] ?? 'ANIME').toString(),
        banner: null,
        cover: _cover(m['images'] as Map<String, dynamic>?),
        genres: _names(m['genres']),
        releaseStatus: (m['status'] ?? '').toString(),
        rating: _score100(m['score']),
      );
    }).toList();
  }

  Future<List<AnilistSearchResult>> search(String query) async {
    final data = await _get("/anime?q=${Uri.encodeQueryComponent(query)}&limit=15&sfw=true");
    final list = (data['data'] as List?) ?? [];
    return list.map<AnilistSearchResult>((raw) {
      final m = raw as Map<String, dynamic>;
      return AnilistSearchResult(
        cover: _cover(m['images'] as Map<String, dynamic>?),
        id: m['mal_id'] ?? 0,
        idMal: m['mal_id'] is int ? m['mal_id'] as int : null,
        title: _title(m),
        rating: _score10(m['score']),
        totalEpisodes: m['episodes'] is int ? m['episodes'] as int : null,
      );
    }).toList();
  }

  Future<AnilistInfo> getAnimeInfo(int id) async {
    final full = await _get("/anime/$id/full");
    final m = full['data'] as Map<String, dynamic>;

    List<Map<String, dynamic>> characters = [];
    try {
      final charData = await _get("/anime/$id/characters");
      final charList = (charData['data'] as List?) ?? [];
      characters = charList.take(24).map<Map<String, dynamic>>((raw) {
        final c = raw as Map<String, dynamic>;
        final node = c['character'] as Map<String, dynamic>? ?? {};
        return {
          'name': (node['name'] ?? '').toString(),
          'role': (c['role'] ?? '').toString(),
          'image': _cover(node['images'] as Map<String, dynamic>?),
        };
      }).toList();
    } catch (e) {
      Logs.app.log("Jikan characters failed for $id: $e");
    }

    List<AnilistAnimeRelatedRecommendation> recommended = [];
    try {
      final recData = await _get("/anime/$id/recommendations");
      final recList = (recData['data'] as List?) ?? [];
      recommended = recList.take(20).map<AnilistAnimeRelatedRecommendation>((raw) {
        final entry = (raw as Map<String, dynamic>)['entry'] as Map<String, dynamic>? ?? {};
        return AnilistAnimeRelatedRecommendation(
          id: entry['mal_id'] ?? 0,
          title: {'english': null, 'romaji': (entry['title'] ?? '').toString(), 'native': null},
          cover: _cover(entry['images'] as Map<String, dynamic>?),
          type: 'ANIME',
          rating: null,
        );
      }).toList();
    } catch (e) {
      Logs.app.log("Jikan recommendations failed for $id: $e");
    }

    final aired = m['aired'] as Map<String, dynamic>? ?? {};
    final airedProp = aired['prop'] as Map<String, dynamic>? ?? {};
    String formatProp(String key) {
      final p = airedProp[key] as Map<String, dynamic>?;
      if (p == null) return '';
      final day = p['day'];
      final month = p['month'];
      final year = p['year'];
      final monthName = MonthnumberToMonthName(month is int ? month : null)?['short'] ?? '';
      return '${day ?? ''} $monthName ${year ?? ''}'.trim();
    }

    final durationRaw = (m['duration'] ?? '').toString();
    final durationDigits = RegExp(r'\d+').firstMatch(durationRaw)?.group(0) ?? '';

    final studios = _names(m['studios']);
    final tags = <String>{..._names(m['themes']), ..._names(m['demographics'])}.toList();

    return AnilistInfo(
      title: _title(m),
      aired: {'start': formatProp('from'), 'end': formatProp('to')},
      banner: null,
      cover: _cover(m['images'] as Map<String, dynamic>?),
      duration: durationDigits,
      episodes: m['episodes'] is int ? m['episodes'] as int : null,
      genres: _names(m['genres']),
      characters: characters,
      nextAiringEpisode: (airingAt: '', timeLeft: '', episode: ''),
      rating: _score10(m['score']),
      recommended: recommended,
      related: [],
      status: (m['status'] ?? '').toString(),
      type: (m['type'] ?? 'ANIME').toString(),
      studios: studios,
      synonyms: _names(m['title_synonyms']),
      synopsis: (m['synopsis'] ?? '').toString().replaceAll(RegExp(r'\n+'), '\n'),
      tags: tags,
      mediaListStatus: null,
      alternateDatabases: [AlternateDatabaseId(database: Databases.mal, id: id)],
      listId: null,
    );
  }

  Future<UpdatesPage> updates(UpdatesKind kind, int page) async {
    if (kind == UpdatesKind.episodes) {
      final data = await _get("/watch/episodes?page=$page");
      final list = (data['data'] as List?) ?? [];
      final hasNext = (data['pagination']?['has_next_page'] ?? false) == true;
      final items = list.map<UpdateItem>((raw) {
        final entry = (raw as Map<String, dynamic>)['entry'] as Map<String, dynamic>? ?? {};
        return UpdateItem(
          id: entry['mal_id'] ?? 0,
          title: (entry['title'] ?? '').toString(),
          cover: _cover(entry['images'] as Map<String, dynamic>?),
        );
      }).toList();
      return UpdatesPage(items: items, hasNextPage: hasNext);
    }
    final data = await _get("/seasons/now?page=$page&limit=20");
    final list = (data['data'] as List?) ?? [];
    final hasNext = (data['pagination']?['has_next_page'] ?? false) == true;
    final items = list.map<UpdateItem>((raw) {
      final m = raw as Map<String, dynamic>;
      final t = _title(m);
      return UpdateItem(
        id: m['mal_id'] ?? 0,
        title: (t['english'] ?? t['romaji'] ?? '').toString(),
        cover: _cover(m['images'] as Map<String, dynamic>?),
        rating: _score10(m['score']),
      );
    }).toList();
    return UpdatesPage(items: items, hasNextPage: hasNext);
  }
}
