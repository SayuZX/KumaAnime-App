import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import 'package:kumaanime/core/anime/extractors/pencuriExtractors.dart' as pencuri_ext;
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/pencuriTypes.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/env.dart';
import 'package:kumaanime/core/app/logging.dart';

enum PencuriCategory { latest, movies, mostViewed, mostRating, topImdb }

class PencuriMovieProvider extends AnimeProvider implements AnimeLangSource {
  static const sourceId = 'pencuri';
  static const _defaultBase = "https://ww44.pencurimovie.baby";
  static const _defaultMirrors = ["https://ww44.pencurimovie.baby", "https://pencurimovie.baby"];

  static String? _siteOrigin;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36';

  static const _headers = {
    'User-Agent': _ua,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'id,en;q=0.9',
  };

  static const _requestTimeout = Duration(seconds: 15);
  static const _embedTimeout = Duration(seconds: 25);
  static const _extractConcurrency = 3;

  String get _configuredBase {
    final env = KumaAnimeEnvironment.pencuriBaseUrl;
    if (env.isNotEmpty) return env.replaceAll(RegExp(r'/+$'), '');
    return _defaultBase;
  }

  String get _baseUrl => _siteOrigin ?? _configuredBase;

  List<String> get _allBases {
    final list = <String>[];
    for (final b in [_siteOrigin, _configuredBase, ..._defaultMirrors]) {
      if (b != null && b.isNotEmpty && !list.contains(b)) list.add(b);
    }
    return list;
  }

  @override
  String get providerName => "pencurimovie";
  @override
  String get playerSourceId => "pencurimovie_inbuilt";
  @override
  String get watchedNamespace => "pencuri";

  static String categoryPath(PencuriCategory category) {
    switch (category) {
      case PencuriCategory.latest:
      case PencuriCategory.movies:
        return '/movies';
      case PencuriCategory.mostViewed:
        return '/most-viewed';
      case PencuriCategory.mostRating:
        return '/most-rating';
      case PencuriCategory.topImdb:
        return '/top-imdb';
    }
  }

  bool _isChallenge(int status, String body) {
    if (status == 429) return true;
    if (status != 403 && status != 503) return false;
    return body.contains('<title>Just a moment') || body.contains('cf-browser-verification');
  }

  void _learnSite(Document doc) {
    final og = doc.querySelector('meta[property="og:url"]')?.attributes['content'];
    final uri = og == null ? null : Uri.tryParse(og.trim());
    if (uri != null && uri.hasScheme && uri.host.contains('pencuri')) {
      _siteOrigin = '${uri.scheme}://${uri.host}';
    }
  }

  PencuriException _wrapError(Object e, String url) {
    if (e is PencuriException) return e;
    if (e is TimeoutException) return PencuriException(PencuriErrorKind.timeout, url: url);
    if (e is SocketException || e is http.ClientException || e is HandshakeException) {
      return PencuriException(PencuriErrorKind.network, url: url, message: e.toString());
    }
    if (e is FormatException) {
      return PencuriException(PencuriErrorKind.invalidResponse, url: url, message: e.message);
    }
    return PencuriException(PencuriErrorKind.network, url: url, message: e.toString());
  }

  Future<http.Response> _fetch(String url, Map<String, String> headers) async {
    try {
      return await StreamResilience.get(
        url,
        headers: headers,
        timeout: _requestTimeout,
        maxAttempts: 2,
        preferDoh: true,
      );
    } catch (e) {
      throw _wrapError(e, url);
    }
  }

  Future<(Document, String)> _getDocWithFallback(String path) async {
    PencuriException? lastError;
    final bases = path.startsWith('http') ? [''] : _allBases;
    for (final base in bases) {
      final url = path.startsWith('http') ? path : "$base$path";
      try {
        final res = await _fetch(url, _headers);
        if (_isChallenge(res.statusCode, res.body)) {
          lastError = PencuriException(PencuriErrorKind.blocked, statusCode: res.statusCode, url: url);
          continue;
        }
        if (res.statusCode == 404) {
          throw PencuriException(PencuriErrorKind.notFound, statusCode: 404, url: url);
        }
        if (res.statusCode != 200) {
          lastError = PencuriException(PencuriErrorKind.http, statusCode: res.statusCode, url: url);
          continue;
        }
        if (res.body.length <= 600) {
          lastError = PencuriException(PencuriErrorKind.invalidResponse, statusCode: 200, url: url, message: 'body too short');
          continue;
        }
        final doc = html.parse(res.body);
        _learnSite(doc);
        return (doc, _siteOrigin ?? base);
      } on PencuriException catch (e) {
        if (e.kind == PencuriErrorKind.notFound) rethrow;
        lastError = e;
      } catch (e) {
        lastError = _wrapError(e, url);
      }
    }
    Logs.app.log('<PENCURI> request failed: $lastError');
    throw lastError ?? const PencuriException(PencuriErrorKind.network, message: 'PencuriMovie unreachable');
  }

  Future<Document> _getDoc(String pathOrUrl) async {
    final (doc, _) = await _getDocWithFallback(pathOrUrl);
    return doc;
  }

  String _absUrl(String? href, {String? baseOverride}) {
    final base = baseOverride ?? _baseUrl;
    if (href == null || href.isEmpty) return '';
    if (href.startsWith('http')) return href;
    if (href.startsWith('//')) return 'https:$href';
    if (href.startsWith('/')) return '$base$href';
    return '$base/$href';
  }

  String? _clean(String? s) {
    if (s == null) return null;
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.isEmpty ? null : t;
  }

  String _slug(String? href) {
    if (href == null || href.isEmpty) return '';
    try {
      final segs = Uri.parse(href).pathSegments.where((e) => e.isNotEmpty).toList();
      return segs.isEmpty ? '' : segs.last;
    } catch (_) {
      return RegExp(r'/([^/]+)/?$').firstMatch(href)?.group(1) ?? '';
    }
  }

  static final _nonMovieSegments = RegExp(
    r'/(genre|country|page|most-viewed|most-rating|top-imdb|movies|series|episode|tvshows?|request-movie|tutorial-download|contact-us|wp-content|wp-admin|tag|author|quality|release-year|director|stars)(/|$)',
    caseSensitive: false,
  );

  bool _isMovieHref(String href) {
    if (href.isEmpty || href == '/' || href.startsWith('#') || href.startsWith('javascript')) return false;
    final uri = Uri.tryParse(href);
    if (uri == null) return false;
    if (uri.host.isNotEmpty && !uri.host.contains('pencuri')) return false;
    final segs = uri.pathSegments.where((e) => e.isNotEmpty).toList();
    if (segs.length != 1) return false;
    return !_nonMovieSegments.hasMatch(uri.path);
  }

  bool _isLanguageGenre(String genreId) {
    final low = genreId.toLowerCase();
    return low == 'subbed' || low == 'dubbed' || low.startsWith('subbed/') || low.startsWith('dubbed/');
  }

  String _stripYear(String title) => title.replaceFirst(RegExp(r'\s*\((19|20)\d{2}\)\s*$'), '').trim();

  int? _yearIn(String? text) {
    if (text == null) return null;
    final m = RegExp(r'\b(19|20)\d{2}\b').firstMatch(text);
    return m == null ? null : int.tryParse(m.group(0)!);
  }

  String _sizedPoster(String url, String size) {
    if (!url.contains('image.tmdb.org/t/p/')) return url;
    return url.replaceFirst(RegExp(r'/t/p/(w\d+|original)/'), '/t/p/$size/');
  }

  String _imageOf(Element? scope) {
    if (scope == null) return '';
    final img = scope.querySelector('img.mli-thumb, img.thumb, img');
    for (final c in [img?.attributes['data-src'], img?.attributes['data-lazy-src'], img?.attributes['src']]) {
      final v = _clean(c);
      if (v != null && !v.startsWith('data:')) return v.split(' ').first;
    }
    final style = scope.querySelector('.mvic-thumb')?.attributes['style'] ?? scope.attributes['style'] ?? '';
    final m = RegExp(r'''url\(\s*['"]?([^'")]+)['"]?\s*\)''').firstMatch(style);
    return m?.group(1)?.trim() ?? '';
  }

  List<String> _genreTitles(Iterable<Element> links) {
    final out = <String>[];
    for (final a in links) {
      final gid = _genreSlug(a.attributes['href']);
      final t = _clean(a.text);
      if (gid.isEmpty || t == null || _isLanguageGenre(gid) || out.contains(t)) continue;
      out.add(t);
    }
    return out;
  }

  List<Lk21Film> _parseMlItems(Document doc, {String? baseUsed, bool skipSticky = false}) {
    final items = <Lk21Film>[];
    final seen = <String>{};
    for (final el in doc.querySelectorAll('.ml-item')) {
      if (skipSticky && el.classes.contains('ml-item-sticky')) continue;
      final a = el.querySelector('a.ml-mask[href]') ?? el.querySelector('a[href]');
      if (a == null) continue;
      final href = a.attributes['href'] ?? '';
      if (!_isMovieHref(href)) continue;
      final id = _slug(href);
      if (id.length < 3 || !seen.add(id)) continue;

      final img = el.querySelector('img');
      final rawTitle = _clean(el.querySelector('.mli-info h2')?.text) ??
          _clean(a.attributes['oldtitle']) ??
          _clean(a.attributes['title']) ??
          _clean(img?.attributes['alt']) ??
          '';
      final title = _stripYear(rawTitle);
      if (title.length < 2) continue;

      final imdb = RegExp(r'IMDb:\s*([\d.]+)').firstMatch(el.querySelector('.jt-imdb')?.text ?? '')?.group(1);
      final rating = double.tryParse(imdb ?? '');

      int? year = pencuriInt(_clean(el.querySelector('.jt-info a[href*="release-year"]')?.text));
      year ??= _yearIn(rawTitle);

      String? duration;
      for (final ji in el.querySelectorAll('.jt-info')) {
        final t = _clean(ji.text) ?? '';
        if (RegExp(r'^\d+\s*min', caseSensitive: false).hasMatch(t)) {
          duration = t;
          break;
        }
      }

      items.add(Lk21Film(
        filmId: id,
        title: title,
        poster: _sizedPoster(_absUrl(_imageOf(el), baseOverride: baseUsed), 'w342'),
        quality: _clean(el.querySelector('.mli-quality-text, .mli-quality')?.text),
        rating: rating != null && rating > 0 ? rating : null,
        year: year,
        duration: duration,
        genres: _genreTitles(el.querySelectorAll('.block a[href*="/genre/"]')),
        type: 'movie',
        source: sourceId,
      ));
    }
    return items;
  }

  int? _lastPageOf(Document doc) {
    final pag = doc.querySelector('ul.pagination');
    if (pag == null) return null;
    int? last;
    for (final a in pag.querySelectorAll('a')) {
      final href = a.attributes['href'] ?? '';
      final n = int.tryParse(RegExp(r'/page/(\d+)').firstMatch(href)?.group(1) ?? a.text.trim());
      if (n != null && (last == null || n > last)) last = n;
    }
    return last;
  }

  Lk21PagedResult _pageResult(List<Lk21Film> items, Document doc, int page) {
    final last = _lastPageOf(doc);
    if (items.isEmpty) return Lk21PagedResult(items: const [], hasNextPage: false, page: page, lastPage: page - 1);
    final lastPage = last == null || last < page ? page : last;
    return Lk21PagedResult(items: items, hasNextPage: page < lastPage, page: page, lastPage: lastPage);
  }

  Future<Lk21PagedResult> _paginate(String path, {int page = 1}) async {
    final clean = path.replaceAll(RegExp(r'/+$'), '');
    final p = page <= 1 ? '$clean/' : '$clean/page/$page/';
    try {
      final (doc, baseUsed) = await _getDocWithFallback(p);
      return _pageResult(_parseMlItems(doc, baseUsed: baseUsed, skipSticky: true), doc, page);
    } on PencuriException catch (e) {
      if (e.kind == PencuriErrorKind.notFound && page > 1) {
        return Lk21PagedResult(items: const [], hasNextPage: false, page: page, lastPage: page - 1);
      }
      rethrow;
    }
  }

  Future<Lk21PagedResult> getCategory(PencuriCategory category, {int page = 1}) =>
      _paginate(categoryPath(category), page: page);

  Future<Lk21PagedResult> getFilmsByGenre(String genreId, {int page = 1}) =>
      _paginate('/genre/${genreId.replaceAll(RegExp(r'^/+|/+$'), '')}', page: page);

  Future<Lk21PagedResult> getFilmsByCountry(String countryId, {int page = 1}) =>
      _paginate('/country/$countryId', page: page);

  Future<Lk21PagedResult> getLatest({int page = 1}) => getCategory(PencuriCategory.movies, page: page);

  Future<Lk21PagedResult> getPopular({int page = 1}) => getCategory(PencuriCategory.mostViewed, page: page);

  Future<Lk21PagedResult> getLatestWidget() async {
    final (doc, baseUsed) = await _getDocWithFallback('/');
    return Lk21PagedResult(items: _parseMlItems(doc, baseUsed: baseUsed), hasNextPage: false);
  }

  @override
  Future<SubIndoPagedResult> getOngoing({int page = 1}) async {
    final r = page == 1 ? await getLatestWidget() : await getLatest(page: page);
    return SubIndoPagedResult(items: r.items.map(_toSubIndo).toList(), hasNextPage: r.hasNextPage);
  }

  @override
  Future<SubIndoPagedResult> getCompleted({int page = 1}) async {
    final r = await getPopular(page: page);
    return SubIndoPagedResult(items: r.items.map(_toSubIndo).toList(), hasNextPage: r.hasNextPage);
  }

  SubIndoAnime _toSubIndo(Lk21Film e) => SubIndoAnime(
        animeId: e.filmId,
        title: e.title,
        poster: e.poster,
        score: e.rating?.toStringAsFixed(1),
        genres: e.genres.map((g) => SubIndoGenre(title: g, genreId: g.toLowerCase().replaceAll(' ', '-'))).toList(),
      );

  String _genreSlug(String? href) {
    if (href == null || href.isEmpty) return '';
    final segs = Uri.tryParse(href)?.pathSegments.where((e) => e.isNotEmpty).toList() ?? const [];
    if (segs.length >= 2 && segs.first == 'genre') return segs.skip(1).join('/');
    return '';
  }

  Future<List<Lk21Genre>> getFilmGenres() async {
    final doc = await _getDoc('/');
    final map = <String, String>{};
    for (final a in doc.querySelectorAll('a[href*="/genre/"]')) {
      final slug = _genreSlug(a.attributes['href']);
      if (slug.isEmpty || _isLanguageGenre(slug) || map.containsKey(slug)) continue;
      final title = _clean(a.text);
      if (title == null || title.length > 30 || RegExp(r'^\d+$').hasMatch(title)) continue;
      map[slug] = title;
    }
    if (map.isEmpty) throw const PencuriException(PencuriErrorKind.invalidResponse, message: 'no genres in page');
    return map.entries.map((e) => Lk21Genre(title: e.value, genreId: e.key)).toList();
  }

  @override
  Future<List<SubIndoGenre>> getGenres() async {
    try {
      final genres = await getFilmGenres();
      return genres.map((g) => SubIndoGenre(title: g.title, genreId: g.genreId)).toList();
    } catch (_) {}
    return _fallbackGenres.map((e) => SubIndoGenre(title: e, genreId: e.toLowerCase().replaceAll(' ', '-'))).toList();
  }

  static const _fallbackGenres = [
    'Action',
    'Adventure',
    'Animation',
    'Comedy',
    'Crime',
    'Drama',
    'Family',
    'Fantasy',
    'History',
    'Horror',
    'Mystery',
    'Romance',
    'Thriller',
  ];

  @override
  Future<SubIndoPagedResult> getByGenre(String genreId, {int page = 1}) async {
    final r = await getFilmsByGenre(genreId, page: page);
    return SubIndoPagedResult(items: r.items.map(_toSubIndo).toList(), hasNextPage: r.hasNextPage);
  }

  Future<Lk21PagedResult> searchFilms(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return Lk21PagedResult(items: const [], hasNextPage: false, page: page, lastPage: 0);
    final enc = Uri.encodeQueryComponent(q);
    final path = page <= 1 ? '/?s=$enc' : '/page/$page/?s=$enc';
    try {
      final (doc, baseUsed) = await _getDocWithFallback(path);
      return _pageResult(_parseMlItems(doc, baseUsed: baseUsed), doc, page);
    } on PencuriException catch (e) {
      if (e.kind == PencuriErrorKind.notFound) {
        return Lk21PagedResult(items: const [], hasNextPage: false, page: page, lastPage: page - 1);
      }
      rethrow;
    }
  }

  @override
  Future<List<SubIndoAnime>> searchAnime(String query) async {
    if (query.trim().isEmpty) return [];
    final r = await searchFilms(query);
    return r.items.map(_toSubIndo).toList();
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final r = await searchAnime(query);
    return r.map((e) => <String, String?>{'name': e.title, 'alias': e.animeId, 'imageUrl': e.poster}).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String aliasId, {bool dub = false}) async {
    final d = await getDetail(aliasId);
    return d.episodeList.map((e) => e.toMap()).toList();
  }

  String? _labeledValue(Iterable<Element> rows, String label) {
    for (final p in rows) {
      final strong = (p.querySelector('strong')?.text ?? '').toLowerCase().replaceAll(':', '').trim();
      if (!strong.contains(label)) continue;
      final links = p.querySelectorAll('a').map((a) => _clean(a.text)).whereType<String>().toList();
      if (links.isNotEmpty) return links.join(', ');
      final whole = _clean(p.text) ?? '';
      final idx = whole.indexOf(':');
      final value = _clean(idx >= 0 ? whole.substring(idx + 1) : whole);
      if (value == null || value.toLowerCase() == 'n/a') return null;
      return value;
    }
    return null;
  }

  String _serverName(String url) {
    switch (pencuri_ext.pencuriHostOf(url)) {
      case pencuri_ext.PencuriHost.dood:
        return 'doodstream';
      case pencuri_ext.PencuriHost.voe:
        return 'voe';
      case pencuri_ext.PencuriHost.streamtape:
        return 'streamtape';
      case pencuri_ext.PencuriHost.mixdrop:
        return 'mixdrop';
      case pencuri_ext.PencuriHost.hgcloud:
        return 'hgcloud';
      case pencuri_ext.PencuriHost.generic:
        final parts = (Uri.tryParse(url)?.host ?? 'server').split('.');
        return parts.length >= 2 ? parts[parts.length - 2] : parts.first;
    }
  }

  String _serverLabel(String name) {
    switch (name) {
      case 'doodstream':
        return 'DoodStream';
      case 'voe':
        return 'VOE';
      case 'streamtape':
        return 'Streamtape';
      case 'mixdrop':
        return 'Mixdrop';
      case 'hgcloud':
        return 'HGCloud';
      default:
        return name.isEmpty ? 'Server' : '${name[0].toUpperCase()}${name.substring(1)}';
    }
  }

  bool isSupportedServer(Lk21Server server) => pencuri_ext.pencuriHostOf(server.url, server.name) != pencuri_ext.PencuriHost.hgcloud;

  Future<Lk21FilmDetail> getFilmDetail(String filmId) async {
    final id = filmId.replaceAll(RegExp(r'^/+|/+$'), '');
    if (id.isEmpty) throw const PencuriException(PencuriErrorKind.notFound, message: 'empty film id');
    final (doc, baseUsed) = await _getDocWithFallback('/$id/');

    final heading = _clean(doc.querySelector('.mvic-desc h3[itemprop="name"]')?.text) ??
        _clean(doc.querySelector('.mvic-desc h3')?.text);
    final ogTitle = _clean(doc.querySelector('meta[property="og:title"]')?.attributes['content'])
        ?.replaceFirst(RegExp(r'\s+[-|–]\s+Pencuri Movie.*$', caseSensitive: false), '');
    final playerFrames = doc.querySelectorAll('.movieplay iframe, #player iframe, iframe[data-src]');
    if (heading == null && playerFrames.isEmpty) {
      throw PencuriException(PencuriErrorKind.notFound, statusCode: 200, url: '$baseUsed/$id/', message: 'film page missing');
    }
    final rawTitle = heading ?? ogTitle ?? id.replaceAll('-', ' ');
    final title = _stripYear(rawTitle);

    var poster = _clean(doc.querySelector('.mvic-thumb img[itemprop="image"]')?.attributes['src']) ??
        _clean(doc.querySelector('meta[property="og:image"]')?.attributes['content']) ??
        _imageOf(doc.querySelector('.mvic-thumb'));
    poster = _sizedPoster(poster, 'w500');

    var synopsis = _clean(doc.querySelector('.mvic-desc .desc .f-desc')?.text) ??
        _clean(doc.querySelector('.mvic-desc [itemprop="description"]')?.text) ??
        '';
    if (synopsis.isEmpty) {
      synopsis = _clean(doc.querySelector('meta[property="og:description"]')?.attributes['content']) ?? '';
    }

    final leftRows = doc.querySelectorAll('.mvici-left p');
    final rightRows = doc.querySelectorAll('.mvici-right p');

    final genres = <Lk21Genre>[];
    for (final a in doc.querySelectorAll('.mvici-left a[href*="/genre/"]')) {
      final gid = _genreSlug(a.attributes['href']);
      final t = _clean(a.text);
      if (gid.isEmpty || t == null || _isLanguageGenre(gid) || genres.any((g) => g.genreId == gid)) continue;
      genres.add(Lk21Genre(title: t, genreId: gid));
    }

    final castText = _labeledValue(leftRows, 'actor') ?? _labeledValue(leftRows, 'cast') ?? _labeledValue(leftRows, 'star');
    final cast = castText == null ? <String>[] : castText.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final release = _labeledValue(rightRows, 'release');
    final ratingText = _clean(doc.querySelector('.mvici-right [itemprop="ratingValue"]')?.text);
    final ratingValue = double.tryParse(ratingText ?? '');

    var trailerUrl = _clean(doc.querySelector('#iframe-trailer')?.attributes['src']) ??
        _clean(doc.querySelector('meta[itemprop="embedUrl"]')?.attributes['content']);
    if (trailerUrl != null && trailerUrl.startsWith('//')) trailerUrl = 'https:$trailerUrl';

    final embedUrls = <String>[];
    for (final iframe in playerFrames) {
      if (iframe.id == 'iframe-trailer') continue;
      var u = _clean(iframe.attributes['data-src'] ?? iframe.attributes['src']);
      if (u == null) continue;
      if (u.startsWith('//')) u = 'https:$u';
      if (!u.startsWith('http')) u = _absUrl(u, baseOverride: baseUsed);
      final low = u.toLowerCase();
      if (low.contains('youtube.com') || low.contains('youtu.be') || embedUrls.contains(u)) continue;
      embedUrls.add(u);
    }

    final nameCount = <String, int>{};
    for (final u in embedUrls) {
      final n = _serverName(u);
      nameCount[n] = (nameCount[n] ?? 0) + 1;
    }
    final nameIndex = <String, int>{};
    final servers = embedUrls.map((u) {
      final name = _serverName(u);
      final index = (nameIndex[name] ?? 0) + 1;
      nameIndex[name] = index;
      final label = (nameCount[name] ?? 0) > 1 ? '${_serverLabel(name)} $index' : _serverLabel(name);
      return Lk21Server(name: name, label: label, url: u);
    }).toList();

    final related = <Lk21Film>[];
    final seenRelated = <String>{id};
    for (final item in doc.querySelectorAll('.movies-list .ml-item')) {
      final a = item.querySelector('a.ml-mask[href]');
      final href = a?.attributes['href'] ?? '';
      if (!_isMovieHref(href)) continue;
      final rid = _slug(href);
      if (rid.length < 3 || !seenRelated.add(rid)) continue;
      final rRaw = _clean(item.querySelector('.mli-info h2')?.text) ?? _clean(a?.attributes['oldtitle']) ?? '';
      final rTitle = _stripYear(rRaw);
      if (rTitle.isEmpty) continue;
      related.add(Lk21Film(
        filmId: rid,
        title: rTitle,
        poster: _sizedPoster(_absUrl(_imageOf(item), baseOverride: baseUsed), 'w342'),
        year: _yearIn(rRaw),
        quality: _clean(item.querySelector('.mli-quality-text')?.text),
        source: sourceId,
      ));
      if (related.length >= 20) break;
    }

    final ep = EpisodeDetails(
      episodeLink: "$baseUsed/$id/",
      episodeNumber: 1,
      episodeTitle: title,
      metadata: jsonEncode({'embeds': embedUrls, 'servers': servers.map((s) => s.toMap()).toList(), 'base': baseUsed}),
    );

    return Lk21FilmDetail(
      filmId: id,
      title: title.isEmpty ? rawTitle : title,
      poster: _absUrl(poster, baseOverride: baseUsed),
      synopsis: synopsis,
      rating: ratingValue != null && ratingValue > 0 ? ratingValue.toStringAsFixed(1) : null,
      duration: _labeledValue(rightRows, 'duration'),
      quality: _labeledValue(rightRows, 'quality'),
      country: _labeledValue(leftRows, 'country'),
      year: (pencuriInt(release) ?? _yearIn(release) ?? _yearIn(rawTitle))?.toString(),
      director: _labeledValue(leftRows, 'director'),
      cast: cast,
      release: release,
      trailerUrl: trailerUrl,
      genres: genres,
      episodeList: [ep],
      embedUrls: embedUrls,
      servers: servers,
      related: related,
      baseUrl: baseUsed,
    );
  }

  String streamMetadataFor(Lk21FilmDetail detail, {Lk21Server? only}) => jsonEncode({
        'embeds': const <String>[],
        'servers': (only == null ? detail.servers : [only]).map((s) => s.toMap()).toList(),
        'base': detail.baseUrl,
      });

  @override
  Future<SubIndoAnimeDetail> getDetail(String filmId) async {
    final d = await getFilmDetail(filmId);
    return SubIndoAnimeDetail(
      title: d.title,
      poster: d.poster,
      synopsis: d.synopsis,
      score: d.rating,
      type: 'Movie',
      status: d.quality ?? 'Completed',
      duration: d.duration,
      aired: d.year,
      studios: d.country,
      genres: d.genres.map((g) => SubIndoGenre(title: g.title, genreId: g.genreId)).toList(),
      episodeList: d.episodeList,
    );
  }

  Map<String, dynamic> _decodeMeta(String? metadata) {
    if (metadata == null || metadata.isEmpty) return {};
    try {
      final dec = jsonDecode(metadata);
      if (dec is Map<String, dynamic>) return dec;
      if (dec is List) return {'embeds': dec.whereType<String>().toList()};
    } catch (_) {
      if (metadata.startsWith('http')) return {'embeds': [metadata]};
    }
    return {};
  }

  List<VideoStream> _parseMasterM3u8(String masterBody, String masterUrl, VideoStream master) {
    final list = <VideoStream>[];
    final lines = masterBody.split('\n');
    for (var i = 0; i < lines.length - 1; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      final res = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line)?.group(1);
      final urlLine = lines[i + 1].trim();
      if (urlLine.isEmpty || urlLine.startsWith('#')) continue;
      final absUrl = urlLine.startsWith('http') ? urlLine : Uri.parse(masterUrl).resolve(urlLine).toString();
      list.add(VideoStream(
        quality: res != null ? '${res}p' : 'Auto',
        url: absUrl,
        server: master.server,
        backup: false,
        customHeaders: master.customHeaders,
      ));
    }
    return list;
  }

  Future<List<VideoStream>> _expandMasters(List<VideoStream> streams) async {
    final out = <VideoStream>[];
    final seen = <String>{};
    for (final s in streams) {
      if (!seen.add(s.url)) continue;
      out.add(s);
      if (!s.url.toLowerCase().contains('.m3u8')) continue;
      try {
        final res = await StreamResilience.get(
          s.url,
          headers: s.customHeaders ?? {'User-Agent': _ua},
          timeout: const Duration(seconds: 8),
          maxAttempts: 2,
          preferDoh: false,
        );
        if (!res.body.contains('#EXT-X-STREAM-INF')) continue;
        for (final v in _parseMasterM3u8(res.body, s.url, s)) {
          if (seen.add(v.url)) out.add(v);
        }
      } catch (_) {}
    }
    return out;
  }

  String _embedKey(String url) {
    final uri = Uri.tryParse(url);
    return uri == null ? url : '${uri.host}${uri.path}';
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    final meta = _decodeMeta(metadata);
    final targets = <Map<String, String>>[];
    final seen = <String>{};

    void addTarget(String url, String? name) {
      if (url.isEmpty || !seen.add(_embedKey(url))) return;
      targets.add({'url': url, 'name': (name == null || name.isEmpty) ? _serverName(url) : name.toLowerCase()});
    }

    if (meta['servers'] is List) {
      for (final s in (meta['servers'] as List).whereType<Map>()) {
        addTarget(pencuriString(s['url']), pencuriOptString(s['name']));
      }
    }
    if (meta['embeds'] is List) {
      for (final e in (meta['embeds'] as List).whereType<String>()) {
        addTarget(e, null);
      }
    }

    if (targets.isEmpty) {
      final detail = await getFilmDetail(_slug(episodeId.startsWith('http') ? episodeId : '$_baseUrl/$episodeId/'));
      for (final s in detail.servers) {
        addTarget(s.url, s.name);
      }
    }

    targets.removeWhere((t) => pencuri_ext.pencuriHostOf(t['url']!, t['name']!) == pencuri_ext.PencuriHost.hgcloud);

    if (targets.isEmpty) {
      update([], true);
      throw const PencuriException(PencuriErrorKind.invalidResponse, message: 'no supported servers');
    }

    final failures = <String>[];
    var produced = false;
    var cursor = 0;

    Future<void> worker() async {
      while (cursor < targets.length) {
        final entry = targets[cursor++];
        final name = entry['name']!;
        try {
          final raw = await pencuri_ext.extractByHost(entry['url']!, name).timeout(_embedTimeout);
          final streams = await _expandMasters(raw);
          if (streams.isEmpty) {
            failures.add('${name.toUpperCase()}: no stream');
            continue;
          }
          produced = true;
          update(streams, false);
        } catch (err) {
          failures.add('${name.toUpperCase()}: ${_failureLabel(err)}');
        }
      }
    }

    await Future.wait(List.generate(targets.length < _extractConcurrency ? targets.length : _extractConcurrency, (_) => worker()));

    update([], true);
    if (!produced) {
      Logs.app.log("<PENCURI> all servers failed -> ${failures.join(' | ')}");
      throw PencuriException(PencuriErrorKind.blocked, message: failures.join(' | '));
    }
  }

  String _failureLabel(Object err) {
    if (err is PencuriException) return err.kind.name;
    if (err is TimeoutException) return 'timeout';
    if (err is SocketException || err is http.ClientException || err is HandshakeException) return 'network';
    return 'error';
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    await getStreams(episodeUrl, update, dub: dub, metadata: metadata);
  }

  Future<Lk21PagedResult> getByYear(String y, {int page = 1}) => _paginate('/release-year/$y', page: page);
  Future<Lk21PagedResult> getByCountry(String c, {int page = 1}) => getFilmsByCountry(c, page: page);
}
