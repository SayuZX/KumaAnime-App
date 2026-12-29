import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';

enum SubIndoMode { ongoing, completed, genre }

class SubIndoCatalog {
  SubIndoCatalog(
    this.source, {
    required Future<bool> Function() isOnline,
    bool desktop = false,
  }) {
    pages = CatalogController(
      fetchPage: _fetch,
      isOnline: isOnline,
      checkNextPageConnection: desktop,
      idOf: desktop ? null : (anime) => anime.animeId,
    );
  }

  final AnimeLangSource source;
  late final CatalogController<SubIndoAnime> pages;
  late final genres = CatalogOptions(source.getGenres);
  SubIndoMode _mode = SubIndoMode.ongoing;
  SubIndoGenre? _genre;

  SubIndoMode get mode => _mode;
  SubIndoGenre? get genre => _genre;

  Future<CatalogLoad> select(SubIndoMode mode, {SubIndoGenre? genre}) {
    assert((mode == SubIndoMode.genre) == (genre != null));
    _mode = mode;
    _genre = genre;
    return reload();
  }

  Future<CatalogLoad> reload({bool fromCache = false}) {
    if (_mode == SubIndoMode.genre) return pages.reload();
    final key = 'subindo_cache_${_mode.name}_${source.runtimeType}';
    return pages.reload(
      readCache: fromCache ? () => _readCache(key) : null,
      writeCache: (items) => _writeCache(key, items),
    );
  }

  Future<CatalogPage<SubIndoAnime>> _fetch(int page, String? query) async {
    if (query != null) {
      return (items: await source.searchAnime(query), hasNextPage: false);
    }
    final result = await switch (_mode) {
      SubIndoMode.ongoing => source.getOngoing(page: page),
      SubIndoMode.completed => source.getCompleted(page: page),
      SubIndoMode.genre => source.getByGenre(_genre!.genreId, page: page),
    };
    return (items: result.items, hasNextPage: result.hasNextPage);
  }

  static Future<void> _writeCache(String key, List<SubIndoAnime> items) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      await box.put(key, jsonEncode(items, toEncodable: (value) => switch (value) {
        SubIndoAnime anime => {
          'animeId': anime.animeId,
          'title': anime.title,
          'poster': anime.poster,
          'episodes': anime.episodes,
          'score': anime.score,
          'status': anime.status,
          'releaseDay': anime.releaseDay,
          'genres': anime.genres,
        },
        SubIndoGenre genre => {'title': genre.title, 'genreId': genre.genreId},
        _ => throw UnsupportedError('Invalid catalog item'),
      }));
    } catch (_) {
      // A failed cache write must not replace a successful network result.
    }
  }

  static Future<CatalogPage<SubIndoAnime>?> _readCache(String key) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      final String? raw = box.get(key);
      if (raw == null || raw.isEmpty) return null;
      final items = [
        for (final item in jsonDecode(raw) as List)
          SubIndoAnime(
            animeId: item['animeId'],
            title: item['title'],
            poster: item['poster'],
            episodes: item['episodes'],
            score: item['score'],
            status: item['status'],
            releaseDay: item['releaseDay'],
            genres: [
              for (final genre in item['genres'] as List? ?? const [])
                SubIndoGenre(title: genre['title'], genreId: genre['genreId']),
            ],
          ),
      ];
      return (items: items, hasNextPage: false);
    } catch (_) {
      return null;
    }
  }
}
