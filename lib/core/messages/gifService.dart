import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

class GifService {
  GifService._();

  static final GifService instance = GifService._();

  static const _baseUrl = 'https://api.giphy.com/v1/gifs';
  static const _recentsKey = 'gif_recents';
  static const _favoritesKey = 'gif_favorites';
  static const _trendingCacheKey = 'gif_trending_cache';

  List<String> _recents = [];
  List<String> _favorites = [];
  bool _loaded = false;

  String get _apiKey => RuntimeKeys.giphyApiKey;

  List<String> get recents => _recents;
  List<String> get favorites => _favorites;

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> load() async {
    if (_loaded) return;
    final box = await _box();
    _recents = ((box.get(_recentsKey) as List?) ?? [])
        .map((e) => e.toString())
        .toList();
    _favorites = ((box.get(_favoritesKey) as List?) ?? [])
        .map((e) => e.toString())
        .toList();
    _loaded = true;
  }

  Future<List<String>> _cachedTrending() async {
    final box = await _box();
    return ((box.get(_trendingCacheKey) as List?) ?? [])
        .map((e) => e.toString())
        .toList();
  }

  Future<List<String>> trending({int limit = 24}) async {
    if (_apiKey.isEmpty) return _cachedTrending();
    final fetched = await _fetch(
      '$_baseUrl/trending?api_key=$_apiKey&limit=$limit&rating=pg-13',
    );
    if (fetched.isNotEmpty) {
      final box = await _box();
      await box.put(_trendingCacheKey, fetched);
      return fetched;
    }
    return _cachedTrending();
  }

  Future<List<String>> search(String query, {int limit = 24}) async {
    if (query.trim().isEmpty) return trending(limit: limit);
    if (_apiKey.isEmpty) return [];
    final encoded = Uri.encodeQueryComponent(query.trim());
    return _fetch(
      '$_baseUrl/search?q=$encoded&api_key=$_apiKey&limit=$limit&rating=pg-13',
    );
  }

  Future<List<String>> _fetch(String url) async {
    try {
      final res =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 || res.statusCode > 299) {
        Logs.messages.log("gif fetch status=${res.statusCode}");
        return [];
      }
      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final results = json is Map ? json['data'] : null;
      if (results is! List) return [];

      final urls = <String>[];
      for (final item in results) {
        if (item is! Map) continue;
        final images = item['images'];
        if (images is! Map) continue;
        final rendition =
            images['fixed_width'] ?? images['downsized'] ?? images['original'];
        final gifUrl =
            rendition is Map ? (rendition['url'] ?? '').toString() : '';
        if (gifUrl.isNotEmpty) urls.add(gifUrl);
      }
      return urls;
    } catch (err) {
      Logs.messages.log("gif fetch failed: $err");
      return [];
    }
  }

  Future<void> addRecent(String url) async {
    await load();
    _recents.remove(url);
    _recents.insert(0, url);
    if (_recents.length > 24) _recents = _recents.sublist(0, 24);
    final box = await _box();
    await box.put(_recentsKey, _recents);
  }

  Future<void> toggleFavorite(String url) async {
    await load();
    if (_favorites.contains(url)) {
      _favorites.remove(url);
    } else {
      _favorites.insert(0, url);
    }
    final box = await _box();
    await box.put(_favoritesKey, _favorites);
  }
}
