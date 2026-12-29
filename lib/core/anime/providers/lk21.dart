import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;

import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/env.dart';

enum Lk21Category { featured, latest, popular, rating, release }

class Lk21Provider extends AnimeProvider implements AnimeLangSource {
  static const _mirrors = [
    "https://tv13.lk21official.cc",
    "https://lk21.de",
    "https://tv12.lk21official.cc",
  ];
  static const _defaultSearchBase = "https://gudangvape.com/";
  static const _defaultThumbBase = "https://poster.assetsy.de/wp-content/uploads/";

  static String? _siteOrigin;
  static String? _searchBase;
  static String? _thumbBase;

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36';

  static const _headers = {
    'User-Agent': _ua,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'id,en;q=0.9',
  };

  static const _requestTimeout = Duration(seconds: 15);

  String get _configuredBase {
    final env = KumaAnimeEnvironment.lk21BaseUrl;
    if (env.isNotEmpty) return env.replaceAll(RegExp(r'/$'), '');
    return _mirrors.first;
  }

  String get _baseUrl => _siteOrigin ?? _configuredBase;

  List<String> get _allBases {
    final list = <String>[];
    for (final b in [_siteOrigin, _configuredBase, ..._mirrors]) {
      if (b != null && b.isNotEmpty && !list.contains(b)) list.add(b);
    }
    return list;
  }

  @override
  String get providerName => "lk21";
  @override
  String get playerSourceId => "lk21_inbuilt";
  @override
  String get watchedNamespace => "lk21";

  static String categoryPath(Lk21Category category) {
    switch (category) {
      case Lk21Category.featured:
        return '/top-movie-today';
      case Lk21Category.latest:
        return '/latest';
      case Lk21Category.popular:
        return '/populer';
      case Lk21Category.rating:
        return '/rating';
      case Lk21Category.release:
        return '/release';
    }
  }

  bool _isChallenge(int status, String body) {
    if (status != 403 && status != 503 && status != 429) return false;
    return body.contains('<title>Just a moment') || body.contains('cf-browser-verification') || status == 429;
  }

  void _learnSite(Document doc) {
    final og = doc.querySelector('meta[property="og:url"]')?.attributes['content'];
    final uri = og == null ? null : Uri.tryParse(og.trim());
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty) _siteOrigin = '${uri.scheme}://${uri.host}';
    final body = doc.body;
    final search = body?.attributes['data-search_url']?.trim();
    if (search != null && search.startsWith('http')) _searchBase = search.endsWith('/') ? search : '$search/';
    final thumb = body?.attributes['data-thumbnail_url']?.trim();
    if (thumb != null && thumb.startsWith('http')) _thumbBase = thumb.endsWith('/') ? thumb : '$thumb/';
  }

  Lk21Exception _wrapError(Object e, String url) {
    if (e is Lk21Exception) return e;
    if (e is TimeoutException) return Lk21Exception(Lk21ErrorKind.timeout, url: url);
    if (e is SocketException || e is http.ClientException || e is HandshakeException) {
      return Lk21Exception(Lk21ErrorKind.network, url: url, message: e.toString());
    }
    if (e is FormatException) return Lk21Exception(Lk21ErrorKind.invalidResponse, url: url, message: e.message);
    return Lk21Exception(Lk21ErrorKind.network, url: url, message: e.toString());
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

  dynamic _decodeJson(String body, String url) {
    try {
      return jsonDecode(body);
    } catch (_) {
      throw Lk21Exception(Lk21ErrorKind.invalidResponse, statusCode: 200, url: url, message: 'response is not JSON');
    }
  }

  Future<(Document, String)> _getDocWithFallback(String path) async {
    Lk21Exception? lastError;
    final bases = path.startsWith('http') ? [''] : _allBases;
    for (final base in bases) {
      final url = path.startsWith('http') ? path : "$base$path";
      try {
        final res = await _fetch(url, _headers);
        if (_isChallenge(res.statusCode, res.body)) {
          lastError = Lk21Exception(Lk21ErrorKind.blocked, statusCode: res.statusCode, url: url);
          continue;
        }
        if (res.statusCode == 404) {
          throw Lk21Exception(Lk21ErrorKind.notFound, statusCode: 404, url: url);
        }
        if (res.statusCode != 200) {
          lastError = Lk21Exception(Lk21ErrorKind.http, statusCode: res.statusCode, url: url);
          continue;
        }
        if (res.body.length <= 800) {
          lastError = Lk21Exception(Lk21ErrorKind.invalidResponse, statusCode: 200, url: url, message: 'body too short');
          continue;
        }
        final doc = html.parse(res.body);
        _learnSite(doc);
        return (doc, _siteOrigin ?? base);
      } on Lk21Exception catch (e) {
        if (e.kind == Lk21ErrorKind.notFound) rethrow;
        lastError = e;
      } catch (e) {
        lastError = _wrapError(e, url);
      }
    }
    throw lastError ?? const Lk21Exception(Lk21ErrorKind.network, message: 'LK21 unreachable');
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
      if (segs.isEmpty) return '';
      if (segs.last == 'nontondrama') return segs.length >= 2 ? segs[segs.length - 2] : '';
      return segs.last;
    } catch (_) {
      return RegExp(r'/([^/]+)/?$').firstMatch(href)?.group(1) ?? '';
    }
  }

  bool _isNav(String href) {
    final l = href.toLowerCase();
    return l.contains('/genre/') ||
        l.contains('/country/') ||
        l.contains('/year/') ||
        l.contains('/page/') ||
        l.contains('/populer') ||
        l.contains('/latest') ||
        l.contains('/most-commented') ||
        l.contains('/rating') ||
        l.contains('/release') ||
        l.contains('/rekomendasi') ||
        l.contains('nontondrama') ||
        l.contains('/cara-install') ||
        l.contains('/privacy') ||
        href == '/' ||
        href == '#';
  }

  String _stripYear(String title) => title.replaceFirst(RegExp(r'\s*\((19|20)\d{2}\)\s*$'), '').trim();

  int? _yearIn(String? text) {
    if (text == null) return null;
    final m = RegExp(r'\((19|20)\d{2}\)').firstMatch(text) ?? RegExp(r'\b(19|20)\d{2}\b').firstMatch(text);
    if (m == null) return null;
    return int.tryParse(m.group(0)!.replaceAll(RegExp(r'[()]'), ''));
  }

  String _imageOf(Element? scope) {
    if (scope == null) return '';
    final img = scope.querySelector('img');
    final candidates = [
      img?.attributes['src'],
      img?.attributes['data-src'],
      scope.querySelector('source[type="image/jpeg"]')?.attributes['srcset'],
      scope.querySelector('source[type="image/jpeg"]')?.attributes['data-srcset'],
    ];
    for (final c in candidates) {
      final v = _clean(c);
      if (v != null && !v.startsWith('data:')) return v.split(' ').first;
    }
    return '';
  }

  List<Lk21Film> _parseArticles(Document doc, {String? baseUsed}) {
    final items = <Lk21Film>[];
    final seen = <String>{};
    for (final article in doc.querySelectorAll('article')) {
      final a = article.querySelector('a[href]');
      if (a == null) continue;
      final href = a.attributes['href'] ?? '';
      if (href.isEmpty || _isNav(href)) continue;
      final id = _slug(href);
      if (id.isEmpty || id.length < 3 || seen.contains(id)) continue;
      final img = article.querySelector('img');
      final rawTitle = _clean(article.querySelector('.poster-title')?.text) ??
          _clean(a.attributes['title']) ??
          _clean(img?.attributes['title']) ??
          _clean(img?.attributes['alt']) ??
          _clean(a.text) ??
          '';
      final title = _stripYear(rawTitle);
      if (title.length < 2 || title.toLowerCase() == 'semua') continue;
      final genreMeta = article.querySelector('meta[itemprop="genre"]')?.attributes['content'] ??
          article.querySelector('.genre')?.text ??
          '';
      final yearText = _clean(article.querySelector('.year')?.text);
      seen.add(id);
      items.add(Lk21Film(
        filmId: id,
        title: title,
        poster: _absUrl(_imageOf(article), baseOverride: baseUsed),
        quality: _clean(article.querySelector('.label')?.text),
        rating: lk21Double(article.querySelector('[itemprop="ratingValue"]')?.text),
        year: lk21Int(yearText) ?? _yearIn(img?.attributes['alt']),
        duration: _clean(article.querySelector('.duration')?.text),
        genres: genreMeta.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList(),
        type: article.querySelector('.episode') != null ? 'series' : 'movie',
      ));
    }
    return items;
  }

  List<Lk21Film> _parseWidget(Document doc, {String? baseUsed}) {
    final items = <Lk21Film>[];
    final seen = <String>{};
    final w = doc.querySelector('[data-type="latest-movies"]');
    if (w == null) return items;
    for (final a in w.querySelectorAll('a[href]')) {
      final href = a.attributes['href'] ?? '';
      if (href.isEmpty || _isNav(href) || href.contains('?page=') || href.contains('/genre/')) continue;
      final id = _slug(href);
      if (id.isEmpty || id.length < 3 || seen.contains(id)) continue;
      final img = a.querySelector('img') ?? a.parent?.querySelector('img');
      var title = _clean(a.querySelector('.poster-title')?.text) ??
          _clean(a.attributes['title']) ??
          _clean(img?.attributes['alt']) ??
          _clean(a.text) ??
          '';
      title = _stripYear(title);
      if (title.length < 2 || title.toLowerCase() == 'semua') continue;
      seen.add(id);
      items.add(Lk21Film(
        filmId: id,
        title: title,
        poster: _absUrl(_imageOf(a), baseOverride: baseUsed),
        quality: _clean(a.querySelector('.label')?.text),
        rating: lk21Double(a.querySelector('[itemprop="ratingValue"]')?.text),
        year: lk21Int(_clean(a.querySelector('.year')?.text)) ?? _yearIn(img?.attributes['alt']),
        duration: _clean(a.querySelector('.duration')?.text),
      ));
    }
    return items;
  }

  int? _lastPageOf(Document doc) {
    final pag = doc.querySelector('ul.pagination');
    if (pag == null) return null;
    var last = 1;
    for (final a in pag.querySelectorAll('a[href]')) {
      final m = RegExp(r'/page/(\d+)').firstMatch(a.attributes['href'] ?? '');
      final n = int.tryParse(m?.group(1) ?? a.text.trim());
      if (n != null && n > last) last = n;
    }
    return last;
  }

  Future<Lk21PagedResult> _paginate(String path, {int page = 1}) async {
    final clean = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
    final p = page <= 1 ? clean : "$clean/page/$page";
    final (doc, baseUsed) = await _getDocWithFallback(p);
    final lastPage = _lastPageOf(doc);
    final redirectedHome = lastPage == null && doc.querySelector('[data-type="latest-movies"]') != null;
    if (redirectedHome || (page > 1 && lastPage == null)) {
      return Lk21PagedResult(items: const [], hasNextPage: false, page: page, lastPage: page - 1);
    }
    final list = _parseArticles(doc, baseUsed: baseUsed).where((e) => !e.isSeries).toList();
    final last = lastPage ?? page;
    return Lk21PagedResult(items: list, hasNextPage: page < last, page: page, lastPage: last);
  }

  Future<Lk21PagedResult> getCategory(Lk21Category category, {int page = 1}) =>
      _paginate(categoryPath(category), page: page);

  Future<Lk21PagedResult> getFilmsByGenre(String genreId, {int page = 1}) => _paginate('/genre/$genreId', page: page);

  Future<Lk21PagedResult> getLatest({int page = 1}) => getCategory(Lk21Category.latest, page: page);
  Future<Lk21PagedResult> getPopular({int page = 1}) => getCategory(Lk21Category.popular, page: page);

  Future<Lk21PagedResult> getLatestWidget() async {
    final (doc, baseUsed) = await _getDocWithFallback('/');
    return Lk21PagedResult(items: _parseWidget(doc, baseUsed: baseUsed), hasNextPage: false);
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

  Future<List<Lk21Genre>> getFilmGenres() async {
    final doc = await _getDoc(categoryPath(Lk21Category.latest));
    final map = <String, String>{};
    for (final o in doc.querySelectorAll('select[name="genre1"] option')) {
      final id = _clean(o.attributes['value']);
      final title = _clean(o.text);
      if (id == null || title == null || map.containsKey(id)) continue;
      map[id] = title;
    }
    if (map.isEmpty) {
      for (final a in doc.querySelectorAll('a[href*="/genre/"]')) {
        final title = _clean(a.text);
        final id = _slug(a.attributes['href']);
        if (title == null || title.length > 28 || id.isEmpty || RegExp(r'^\d+$').hasMatch(id) || map.containsKey(id)) continue;
        map[id] = title;
      }
    }
    if (map.isEmpty) throw const Lk21Exception(Lk21ErrorKind.invalidResponse, message: 'no genres in page');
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

  static const _fallbackGenres = ['Action', 'Adventure', 'Animation', 'Comedy', 'Crime', 'Documentary', 'Drama', 'Family', 'Fantasy', 'History', 'Horror', 'Mystery', 'Romance', 'Sci-Fi', 'Thriller', 'War', 'Western'];

  @override
  Future<SubIndoPagedResult> getByGenre(String genreId, {int page = 1}) async {
    final r = await getFilmsByGenre(genreId, page: page);
    return SubIndoPagedResult(items: r.items.map(_toSubIndo).toList(), hasNextPage: r.hasNextPage);
  }

  Future<void> _ensureSiteKnown() async {
    if (_siteOrigin != null && _searchBase != null) return;
    try {
      await _getDoc(categoryPath(Lk21Category.latest));
    } catch (_) {}
  }

  Future<Lk21PagedResult> searchFilms(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return Lk21PagedResult(items: const [], hasNextPage: false, page: page, lastPage: 0);
    await _ensureSiteKnown();
    final site = _siteOrigin ?? _configuredBase;
    final base = _searchBase ?? _defaultSearchBase;
    final thumbs = _thumbBase ?? _defaultThumbBase;
    final url = '${base}search.php?s=${Uri.encodeQueryComponent(q)}&page=$page';
    final res = await _fetch(url, {
      'User-Agent': _ua,
      'Accept': 'application/json, text/plain, */*',
      'Referer': '$site/search?s=${Uri.encodeQueryComponent(q)}',
      'Origin': site,
    });
    if (_isChallenge(res.statusCode, res.body)) throw Lk21Exception(Lk21ErrorKind.blocked, statusCode: res.statusCode, url: url);
    if (res.statusCode != 200) throw Lk21Exception(Lk21ErrorKind.http, statusCode: res.statusCode, url: url);
    final decoded = _decodeJson(res.body, url);
    if (decoded is! Map) throw Lk21Exception(Lk21ErrorKind.invalidResponse, statusCode: 200, url: url, message: 'unexpected search shape');
    final apiError = lk21OptString(decoded['error']);
    final raw = decoded['data'] ?? decoded['items'];
    final totalPages = lk21Int(decoded['totalPages'] ?? decoded['total_pages']) ?? 0;
    if (apiError != null && raw is! List) {
      throw Lk21Exception(Lk21ErrorKind.http, statusCode: 200, url: url, message: apiError);
    }
    final items = <Lk21Film>[];
    final seen = <String>{};
    if (raw is List) {
      for (final e in raw.whereType<Map>()) {
        final slug = lk21String(e['slug']).replaceAll(RegExp(r'^/+|/+$'), '');
        final type = lk21OptString(e['type'])?.toLowerCase() ?? 'movie';
        if (slug.isEmpty || type != 'movie' || !seen.add(slug)) continue;
        final poster = lk21String(e['poster']);
        final rating = lk21Double(e['rating']);
        final year = lk21Int(e['year']);
        items.add(Lk21Film(
          filmId: slug,
          title: _stripYear(lk21String(e['title'])).isEmpty ? slug.replaceAll('-', ' ') : _stripYear(lk21String(e['title'])),
          poster: poster.isEmpty ? '' : (poster.startsWith('http') ? poster : '$thumbs${poster.replaceFirst(RegExp(r'^/+'), '')}'),
          quality: lk21OptString(e['quality']),
          rating: rating != null && rating > 0 ? rating : null,
          year: year != null && year > 0 ? year : null,
          duration: lk21OptString(e['runtime']),
          type: type,
        ));
      }
    }
    return Lk21PagedResult(items: items, hasNextPage: page < totalPages, page: page, lastPage: totalPages);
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

  String? _detailValue(Document doc, List<String> labels) {
    for (final p in doc.querySelectorAll('.detail p')) {
      final label = _clean(p.querySelector('span')?.text)?.toLowerCase().replaceAll(':', '').trim();
      if (label == null || !labels.contains(label)) continue;
      final links = p.querySelectorAll('a').map((a) => _clean(a.text)).whereType<String>().toList();
      if (links.isNotEmpty) return links.join(', ');
      final whole = _clean(p.text) ?? '';
      final idx = whole.indexOf(':');
      return _clean(idx >= 0 ? whole.substring(idx + 1) : whole);
    }
    return null;
  }

  Future<Lk21FilmDetail> getFilmDetail(String filmId) async {
    final id = filmId.replaceAll(RegExp(r'^/+|/+$'), '');
    if (id.isEmpty) throw const Lk21Exception(Lk21ErrorKind.notFound, message: 'empty film id');
    final (doc, baseUsed) = await _getDocWithFallback('/$id');
    final info = doc.querySelector('.movie-info');
    final h1 = _clean(info?.querySelector('h1')?.text);
    final servers = <Lk21Server>[];
    final seenServers = <String>{};
    for (final s in doc.querySelectorAll('#player-list a[data-url], #player-select option')) {
      final u = _clean(s.attributes['data-url'] ?? s.attributes['value']);
      if (u == null || !seenServers.add(u)) continue;
      final name = (_clean(s.attributes['data-server']) ?? 'p2p').toLowerCase();
      final label = _clean(s.localName == 'option' ? null : s.text) ?? name.toUpperCase();
      servers.add(Lk21Server(name: name, label: label, url: u.startsWith('//') ? 'https:$u' : u));
    }
    if (h1 == null && servers.isEmpty) {
      throw Lk21Exception(Lk21ErrorKind.notFound, statusCode: 200, url: '$baseUsed/$id', message: 'film page missing');
    }

    final rawTitle = h1 ?? _clean(doc.querySelector('meta[property="og:title"]')?.attributes['content']) ?? id.replaceAll('-', ' ');
    final title = _stripYear(rawTitle);
    final poster = _clean(doc.querySelector('meta[property="og:image"]')?.attributes['content']) ??
        _imageOf(doc.querySelector('.detail')).trim();

    var synopsis = _clean(doc.querySelector('.synopsis')?.text) ?? '';
    if (synopsis.length < 20) {
      synopsis = doc.querySelectorAll('.desc p, .entry-content p').map((e) => _clean(e.text) ?? '').where((e) => e.length > 25).join('\n\n');
    }

    String? quality, resolution, duration;
    for (final span in doc.querySelectorAll('.info-tag span')) {
      final t = _clean(span.text);
      if (t == null) continue;
      if (RegExp(r'^\d{3,4}p$', caseSensitive: false).hasMatch(t)) {
        resolution ??= t;
      } else if (RegExp(r'\d+\s*[hm]\b', caseSensitive: false).hasMatch(t) || RegExp(r'^\d{1,2}:\d{2}$').hasMatch(t)) {
        duration ??= t;
      } else {
        quality ??= t;
      }
    }

    final genres = <Lk21Genre>[];
    String? country;
    for (final a in doc.querySelectorAll('.tag-list a[href]')) {
      final href = a.attributes['href'] ?? '';
      final t = _clean(a.text);
      if (t == null) continue;
      if (href.contains('/genre/')) {
        final gid = _slug(href);
        if (gid.isNotEmpty && !genres.any((g) => g.genreId == gid)) genres.add(Lk21Genre(title: t, genreId: gid));
      } else if (href.contains('/country/')) {
        country = country == null ? t : '$country, $t';
      }
    }
    country ??= _detailValue(doc, ['negara', 'country']);

    final ratingEl = doc.querySelector('.rating-number');
    final ratingValue = lk21Double(ratingEl?.attributes['data-base-rating'] ?? ratingEl?.text);
    final votes = lk21Int(doc.querySelector('.rating-users')?.attributes['data-base-votes']);

    final year = _yearIn(rawTitle) ?? _yearIn(_detailValue(doc, ['release', 'rilis']));

    final castText = _detailValue(doc, ['bintang film', 'cast', 'pemeran']);
    final cast = castText == null ? <String>[] : castText.split(',').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

    final related = <Lk21Film>[];
    final seenRelated = <String>{id};
    for (final a in doc.querySelectorAll('.video-list li a[href]')) {
      final href = a.attributes['href'] ?? '';
      if (_isNav(href)) continue;
      final rid = _slug(href);
      if (rid.length < 3 || !seenRelated.add(rid)) continue;
      final rTitle = _stripYear(_clean(a.querySelector('.video-title')?.text) ?? _clean(a.querySelector('img')?.attributes['alt']) ?? '');
      if (rTitle.isEmpty) continue;
      related.add(Lk21Film(
        filmId: rid,
        title: rTitle,
        poster: _absUrl(_imageOf(a), baseOverride: baseUsed),
        year: lk21Int(_clean(a.querySelector('.video-year')?.text)),
      ));
    }

    final seenEmbeds = <String>{};
    final embedUrls = <String>[];
    void addEmbed(String? url) {
      if (url == null || url.isEmpty) return;
      var u = url.trim();
      if (u.startsWith('//')) u = 'https:$u';
      if (!u.startsWith('http')) u = _absUrl(u, baseOverride: baseUsed);
      if (seenEmbeds.contains(u) || u.length < 12) return;
      final low = u.toLowerCase();
      if (low.contains('facebook') || low.contains('twitter') || low.contains('instagram') || low.contains('googletag')) return;
      seenEmbeds.add(u);
      embedUrls.add(u);
    }

    for (final iframe in doc.querySelectorAll('iframe[src]')) addEmbed(iframe.attributes['src']);

    final ep = EpisodeDetails(
      episodeLink: "$baseUsed/$id",
      episodeNumber: 1,
      episodeTitle: title,
      metadata: jsonEncode({'embeds': embedUrls, 'servers': servers.map((s) => s.toMap()).toList(), 'base': baseUsed}),
    );

    return Lk21FilmDetail(
      filmId: id,
      title: title.isEmpty ? rawTitle : title,
      poster: _absUrl(poster, baseOverride: baseUsed),
      synopsis: synopsis,
      rating: ratingValue?.toStringAsFixed(1),
      votes: votes,
      duration: duration,
      quality: quality,
      resolution: resolution,
      country: country,
      year: year?.toString(),
      director: _detailValue(doc, ['sutradara', 'director']),
      cast: cast,
      release: _detailValue(doc, ['release', 'rilis']),
      trailerUrl: _clean(doc.querySelector('a.yt-lightbox')?.attributes['href']),
      genres: genres,
      episodeList: [ep],
      embedUrls: embedUrls,
      servers: servers,
      related: related,
      baseUrl: baseUsed,
    );
  }

  String streamMetadataFor(Lk21FilmDetail detail, {Lk21Server? only}) => jsonEncode({
        'embeds': only == null ? detail.embedUrls : const <String>[],
        'servers': (only == null ? detail.servers : [only]).map((s) => s.toMap()).toList(),
        'base': detail.baseUrl,
      });

  @override
  Future<SubIndoAnimeDetail> getDetail(String filmId) async {
    final d = await getFilmDetail(filmId);
    return SubIndoAnimeDetail(title: d.title, poster: d.poster, synopsis: d.synopsis, score: d.rating, type: 'Movie', status: d.quality ?? 'Completed', duration: d.duration, aired: d.year, studios: d.country, genres: d.genres.map((g) => SubIndoGenre(title: g.title, genreId: g.genreId)).toList(), episodeList: d.episodeList);
  }

  Map<String, dynamic> _decodeMeta(String? metadata) {
    if (metadata == null || metadata.isEmpty) return {};
    try {
      final dec = jsonDecode(metadata);
      if (dec is Map<String, dynamic>) return dec;
      if (dec is List) return {'embeds': dec.whereType<String>().toList()};
      return {};
    } catch (_) {
      if (metadata.startsWith('http')) return {'embeds': [metadata]};
      return {};
    }
  }

  Future<String?> _resolveVideonode(String videonodeUrl) async {
    final host = Uri.tryParse(videonodeUrl)?.host ?? '';
    if (!host.contains('videonode')) return null;
    final match = RegExp(r'/(p2p|turbovip|cast|hydrax)/([^/?]+)').firstMatch(videonodeUrl);
    if (match == null) return null;
    final hostType = match.group(1)!;
    final vidId = match.group(2)!;

    for (var attempt = 0; attempt < 3; attempt++) {
      if (attempt > 0) {
        await Future.delayed(Duration(milliseconds: 600 * attempt));
      }
      try {
        final res = await StreamResilience.post(
          'https://$host/api.php',
          headers: {
            'User-Agent': _ua,
            'Content-Type': 'application/x-www-form-urlencoded',
            'Accept': '*/*',
            'Accept-Language': 'id,en;q=0.9',
            'Referer': videonodeUrl,
            'Origin': 'https://$host',
            'X-Requested-With': 'XMLHttpRequest',
          },
          body: 'host=$hostType&id=$vidId',
          timeout: const Duration(seconds: 15),
          maxAttempts: 2,
          preferDoh: attempt > 0,
        );
        if (res.statusCode != 200) continue;
        final data = jsonDecode(res.body);
        if (data is Map && data['embedUrl'] is String) {
          return data['embedUrl'] as String;
        }
      } catch (_) {}
    }
    Logs.app.log("<LK21> videonode resolve blocked for $hostType/$vidId");
    return null;
  }

  List<VideoStream> _parseMasterM3u8(String masterBody, String masterUrl, String server, String referer) {
    final list = <VideoStream>[];
    final lines = masterBody.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (!line.startsWith('#EXT-X-STREAM-INF')) continue;
      final resMatch = RegExp(r'RESOLUTION=\d+x(\d+)').firstMatch(line);
      final bwMatch = RegExp(r'BANDWIDTH=(\d+)').firstMatch(line);
      String label;
      if (resMatch != null) {
        label = '${resMatch.group(1)}p';
      } else if (bwMatch != null) {
        final bw = int.tryParse(bwMatch.group(1)!) ?? 0;
        if (bw >= 4000000) label = '1080p';
        else if (bw >= 2000000) label = '720p';
        else if (bw >= 900000) label = '480p';
        else if (bw >= 400000) label = '360p';
        else label = '${(bw / 1000).round()}k';
      } else {
        label = 'Auto';
      }
      if (i + 1 >= lines.length) continue;
      final urlLine = lines[i + 1].trim();
      if (urlLine.isEmpty || urlLine.startsWith('#')) continue;
      final absUrl = urlLine.startsWith('http') ? urlLine : Uri.parse(masterUrl).resolve(urlLine).toString();
      list.add(VideoStream(quality: '$label [${server.toUpperCase()}]', url: absUrl, server: server, backup: false, customHeaders: {'Referer': referer, 'User-Agent': _ua}));
    }
    return list;
  }

  String _videonodeKey(String url) {
    final m = RegExp(r'/(p2p|turbovip|cast|hydrax)/([^/?#]+)').firstMatch(url);
    if (m != null) return '${m.group(1)}/${m.group(2)}';
    final uri = Uri.tryParse(url);
    return uri == null ? url : '${uri.host}${uri.path}';
  }

  String _failureLabel(Object err) {
    if (err is Lk21Exception) return err.kind.name;
    if (err is TimeoutException) return 'timeout';
    if (err is SocketException || err is http.ClientException) return 'network';
    return 'error';
  }

  String? _turboDirectUrl(String body) {
    final patterns = [
      RegExp(r'''urlPlay\s*=\s*["']([^"']+)["']'''),
      RegExp(r'''["']?file["']?\s*:\s*["'](https?://[^"']+\.(?:mp4|m3u8)[^"']*)["']'''),
      RegExp(r'''sources?\s*:\s*\[\s*\{[^}]*?["'](https?://[^"']+\.(?:mp4|m3u8)[^"']*)["']'''),
    ];
    for (final re in patterns) {
      final hit = re.firstMatch(body)?.group(1);
      if (hit == null) continue;
      var u = hit.trim().replaceAll(r'\/', '/');
      if (u.startsWith('//')) u = 'https:$u';
      if (!u.startsWith('http') || !_looksPlayable(u)) continue;
      return u;
    }
    return null;
  }

  Future<List<VideoStream>> _extractTurboMaster(String playUrl) async {
    try {
      final res = await StreamResilience.get(playUrl, headers: {..._headers, 'Referer': 'https://videonode.de/'}, timeout: const Duration(seconds: 12), maxAttempts: 2, preferDoh: false);
      final body = res.body;
      final direct = _turboDirectUrl(body);
      if (direct != null) {
        final label = RegExp(r'(\d{3,4})p').firstMatch(direct)?.group(1);
        return [
          VideoStream(
            quality: label == null ? 'TURBOVIP HD' : 'TURBOVIP ${label}p',
            url: direct,
            server: 'turbovip',
            backup: false,
            customHeaders: {'Referer': playUrl, 'User-Agent': _ua},
          )
        ];
      }

      final hashUrl = RegExp(r'data-hash="([^"]+)"').firstMatch(body)?.group(1);
      if (hashUrl == null || hashUrl.isEmpty) return [];

      final masterRes = await StreamResilience.get(hashUrl, headers: {'User-Agent': _ua, 'Referer': playUrl}, timeout: const Duration(seconds: 12), maxAttempts: 2, preferDoh: false);
      if (masterRes.statusCode != 200) {
        return [VideoStream(quality: 'TURBOVIP HLS', url: hashUrl, server: 'turbovip', backup: false, customHeaders: {'Referer': playUrl, 'User-Agent': _ua})];
      }

      final masterBody = masterRes.body;
      if (!masterBody.contains('#EXTM3U')) {
        return [VideoStream(quality: 'TURBOVIP HLS', url: hashUrl, server: 'turbovip', backup: false, customHeaders: {'Referer': playUrl, 'User-Agent': _ua})];
      }

      if (!masterBody.contains('#EXT-X-STREAM-INF')) {
        return [VideoStream(quality: 'TURBOVIP HLS [720p]', url: hashUrl, server: 'turbovip', backup: false, customHeaders: {'Referer': playUrl, 'User-Agent': _ua})];
      }

      final parsed = _parseMasterM3u8(masterBody, hashUrl, 'turbovip', playUrl);

      final streams = <VideoStream>[];
      streams.add(VideoStream(quality: 'TURBOVIP Auto [Multi]', url: hashUrl, server: 'turbovip', backup: false, customHeaders: {'Referer': playUrl, 'User-Agent': _ua}));

      final seenUrls = {hashUrl};
      for (final s in parsed) {
        if (seenUrls.contains(s.url)) continue;
        seenUrls.add(s.url);
        streams.add(s);
      }

      streams.sort((a, b) {
        int p(String q) {
          if (q.contains('Multi')) return 9999;
          final m = RegExp(r'(\d+)p').firstMatch(q);
          return m != null ? int.tryParse(m.group(1)!) ?? 0 : 0;
        }
        return p(b.quality).compareTo(p(a.quality));
      });

      return streams;
    } catch (_) {
      return [];
    }
  }

  Future<List<VideoStream>> _extractHydraxMp4(String playUrl) async {
    try {
      final res = await StreamResilience.get(playUrl, headers: {..._headers, 'Referer': 'https://videonode.de/'}, timeout: const Duration(seconds: 15), maxAttempts: 2, preferDoh: false);
      final body = res.body;

      final mp4Urls = <String, String>{};

      for (final m in RegExp(r'''https?:\/\/[^\s"'<>]+\.mp4[^\s"'<>]*''', caseSensitive: false).allMatches(body)) {
        var u = m.group(0)!.replaceAll(r'\/', '/');
        if (u.contains('fife') || u.contains('googleusercontent') || u.contains('gvt1.com')) continue;
        final qualityMatch = RegExp(r'''(\d{3,4})p''').firstMatch(u);
        final label = qualityMatch != null ? '${qualityMatch.group(1)}p' : 'HD';
        if (!mp4Urls.containsKey(label) || label == '1080p') mp4Urls[label] = u;
      }

      for (final m in RegExp(r'''"file"\s*:\s*"([^"]+\.mp4[^"]*)"''').allMatches(body)) {
        var u = m.group(1)!;
        if (u.startsWith('//')) u = 'https:$u';
        final labelMatch = RegExp(r'''(\d{3,4})p''').firstMatch(u);
        final label = labelMatch != null ? '${labelMatch.group(1)}p' : 'HD';
        if (!mp4Urls.containsKey(label) || label == '1080p') mp4Urls[label] = u;
      }

      for (final m in RegExp(r'''sources\s*:\s*\[([^\]]+)\]''', dotAll: true).allMatches(body)) {
        final srcBlock = m.group(1)!;
        for (final fm in RegExp(r'''["']file["']\s*:\s*["']([^"']+)["']''').allMatches(srcBlock)) {
          var u = fm.group(1)!;
          if (u.startsWith('//')) u = 'https:$u';
          if (!u.contains('.mp4') && !u.contains('.m3u8')) continue;
          final qMatch = RegExp(r'''["']label["']\s*:\s*["']([^"']+)["']''').firstMatch(srcBlock.substring(fm.start, (fm.start + 200).clamp(0, srcBlock.length)));
          final label = qMatch?.group(1) ?? 'HD';
          if (!mp4Urls.containsKey(label) || label.contains('1080')) mp4Urls[label] = u;
        }
      }

      if (mp4Urls.isEmpty) return [];

      final streams = <VideoStream>[];
      for (final e in mp4Urls.entries) {
        final q = e.key.contains('p') ? e.key : '${e.key} [HYDRAX]';
        final finalQ = q.toUpperCase().contains('HYDRAX') ? q : '$q [HYDRAX]';
        streams.add(VideoStream(quality: finalQ, url: e.value, server: 'hydrax', backup: false, customHeaders: {'Referer': playUrl, 'User-Agent': _ua}));
      }

      streams.sort((a, b) {
        int p(String q) {
          final m = RegExp(r'(\d+)p').firstMatch(q);
          return m != null ? int.tryParse(m.group(1)!) ?? 0 : 0;
        }
        return p(b.quality).compareTo(p(a.quality));
      });

      if (streams.any((s) => s.quality.contains('1080'))) return streams;

      return streams;
    } catch (_) {
      return [];
    }
  }

  Future<List<VideoStream>> _extractPlaycdn(String pageUrl, String referer) async {
    try {
      final uri = Uri.parse(pageUrl);
      final segments = uri.pathSegments.where((e) => e.isNotEmpty).toList();
      if (segments.isEmpty) return [];
      final slug = segments.last;
      final verifyUrl = '${uri.scheme}://${uri.host}/verify/${Uri.encodeComponent(slug)}';
      final res = await StreamResilience.get(verifyUrl, headers: {
        'User-Agent': _ua,
        'Referer': pageUrl,
        'X-Requested-With': 'XMLHttpRequest',
      }, timeout: const Duration(seconds: 12), maxAttempts: 2, preferDoh: false);
      if (res.statusCode != 200) return [];
      final decoded = jsonDecode(res.body);
      if (decoded is! Map) return [];
      final fileUrl = lk21OptString(decoded['fileUrl']);
      if (fileUrl == null || !_looksPlayable(fileUrl)) return [];

      final headers = {'Referer': '${uri.scheme}://${uri.host}/', 'User-Agent': _ua};
      try {
        final master = await StreamResilience.get(fileUrl, headers: headers, timeout: const Duration(seconds: 10), maxAttempts: 2, preferDoh: false);
        if (master.body.contains('#EXT-X-STREAM-INF')) {
          final parsed = _parseMasterM3u8(master.body, fileUrl, 'p2p', pageUrl);
          if (parsed.isNotEmpty) return parsed;
        }
      } catch (_) {}

      final label = RegExp(r'(\d{3,4})p?\.m3u8').firstMatch(fileUrl)?.group(1);
      return [
        VideoStream(
          quality: label == null ? 'LK21 P2P' : 'LK21 P2P ${label}p',
          url: fileUrl,
          server: 'p2p',
          backup: false,
          customHeaders: headers,
        )
      ];
    } catch (_) {
      return [];
    }
  }

  bool _looksPlayable(String url) {
    final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
    return path.endsWith('.m3u8') ||
        path.endsWith('.mp4') ||
        path.endsWith('.mkv') ||
        path.endsWith('.webm') ||
        path.contains('.m3u8') ||
        path.contains('.mp4');
  }

  Future<List<VideoStream>> _extractGenericVariants(String pageUrl, String host, String referer) async {
    try {
      final res = await StreamResilience.get(pageUrl, headers: {..._headers, 'Referer': referer}, timeout: const Duration(seconds: 12), maxAttempts: 2, preferDoh: false);
      final body = res.body;
      final foundM3u8 = RegExp(r'''https?:\\?/\\?/[^"'\s<>]+\.m3u8[^"'\s<>]*''').allMatches(body).map((m) => m.group(0)!.replaceAll(r'\/', '/')).toList();
      if (foundM3u8.isEmpty) return [];
      final masterUrl = foundM3u8.first;
      try {
        final masterRes = await StreamResilience.get(masterUrl, headers: {'User-Agent': _ua, 'Referer': pageUrl}, timeout: const Duration(seconds: 10), maxAttempts: 2, preferDoh: false);
        if (masterRes.body.contains('#EXTM3U') && masterRes.body.contains('#EXT-X-STREAM-INF')) {
          final parsed = _parseMasterM3u8(masterRes.body, masterUrl, host, pageUrl);
          if (parsed.isNotEmpty) return parsed;
        }
      } catch (_) {}
      return [VideoStream(quality: 'HLS Auto [$host]', url: masterUrl, server: host, backup: false, customHeaders: {'Referer': referer, 'User-Agent': _ua})];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    var finished = false;
    void emit(List<VideoStream> l, bool done) {
      update(l, done);
      if (done) finished = true;
    }

    final meta = _decodeMeta(metadata);
    List<String> embeds = [];
    List<Map<String, dynamic>> servers = [];

    if (meta.containsKey('embeds')) embeds = (meta['embeds'] as List).whereType<String>().toList();
    if (meta.containsKey('servers') && meta['servers'] is List) {
      servers = (meta['servers'] as List).whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
    } else if (metadata != null && metadata.startsWith('http')) {
      embeds = [metadata];
    }

    if (embeds.isEmpty && servers.isEmpty) {
      try {
        final doc = await _getDoc(episodeId.startsWith('http') ? episodeId : "${_baseUrl}/$episodeId/");
        for (final f in doc.querySelectorAll('iframe[src]')) {
          final src = f.attributes['src'];
          if (src != null && src.isNotEmpty) embeds.add(_absUrl(src));
        }
        for (final a in doc.querySelectorAll('#player-list a[data-url]')) {
          final u = a.attributes['data-url'] ?? '';
          final n = a.attributes['data-server'] ?? a.text.trim().toLowerCase();
          if (u.isNotEmpty) servers.add({'url': u, 'name': n.isEmpty ? 'p2p' : n});
        }
      } catch (_) {}
    }

    if (embeds.isEmpty && servers.isEmpty) {
      emit([], true);
      return;
    }

    final failures = <String>[];
    var produced = false;

    final videonodeServers = <Map<String, dynamic>>[];
    final seenVideonode = <String>{};
    for (final s in servers) {
      final u = (s['url'] ?? '').toString();
      if (!u.contains('videonode.de')) continue;
      if (!seenVideonode.add(_videonodeKey(u))) continue;
      videonodeServers.add(s);
    }
    for (final e in embeds) {
      if (!e.contains('videonode.de')) continue;
      if (!seenVideonode.add(_videonodeKey(e))) continue;
      final name = RegExp(r'/(p2p|turbovip|cast|hydrax)/').firstMatch(e)?.group(1) ?? 'p2p';
      videonodeServers.add({'url': e, 'name': name});
    }

    if (videonodeServers.isNotEmpty) {
      for (var i = 0; i < videonodeServers.length; i++) {
        final srv = videonodeServers[i];
        if (i > 0) await Future.delayed(const Duration(milliseconds: 350));
        try {
          final vUrl = srv['url'].toString();
          final sName = (srv['name'] ?? 'p2p').toString().toLowerCase();
          final finalUrl = await _resolveVideonode(vUrl);

          if (finalUrl == null) {
            failures.add('${sName.toUpperCase()}: unreachable');
            continue;
          }

          if (finalUrl.contains('turboviplay.com') || finalUrl.contains('emturbovid.com') || finalUrl.contains('turbovip') || finalUrl.contains('turbosplayer') || finalUrl.contains('cdn2.turboviplay.com')) {
            if (finalUrl.contains('.m3u8')) {
              try {
                final mr = await StreamResilience.get(finalUrl, headers: {'User-Agent': _ua, 'Referer': vUrl}, timeout: const Duration(seconds: 10), maxAttempts: 2, preferDoh: false);
                if (mr.body.contains('#EXTM3U') && mr.body.contains('#EXT-X-STREAM-INF')) {
                  final parsed = _parseMasterM3u8(mr.body, finalUrl, sName.isEmpty ? 'turbovip' : sName, vUrl);
                  if (parsed.isNotEmpty) {
                    update(parsed, false);
                    produced = true;
                    continue;
                  }
                }
              } catch (_) {}
            }
            final turboStreams = await _extractTurboMaster(finalUrl);
            if (turboStreams.isNotEmpty) {
              update(turboStreams, false);
              produced = true;
            } else if (_looksPlayable(finalUrl)) {
              update([VideoStream(quality: '${sName.toUpperCase()} HLS', url: finalUrl, server: sName, backup: false, customHeaders: {'Referer': vUrl, 'User-Agent': _ua})], false);
              produced = true;
            } else {
              failures.add('${sName.toUpperCase()}: no playable source');
            }
          } else if (finalUrl.contains('abyss') || finalUrl.contains('hydrax') || sName == 'hydrax') {
            final hydraxStreams = await _extractHydraxMp4(finalUrl);
            if (hydraxStreams.isNotEmpty) {
              update(hydraxStreams, false);
              produced = true;
            } else if (_looksPlayable(finalUrl)) {
              update([VideoStream(quality: 'HYDRAX 1080p [HYDRAX]', url: finalUrl, server: 'hydrax', backup: false, customHeaders: {'Referer': vUrl, 'User-Agent': _ua})], false);
              produced = true;
            } else {
              failures.add('HYDRAX: protected player');
            }
          } else if (finalUrl.contains('playcdn.de')) {
            final playcdnStreams = await _extractPlaycdn(finalUrl, vUrl);
            if (playcdnStreams.isNotEmpty) {
              update(playcdnStreams, false);
              produced = true;
            } else {
              failures.add('${sName.toUpperCase()}: verify failed');
            }
          } else {
            final variants = await _extractGenericVariants(finalUrl, sName, vUrl);
            if (variants.isNotEmpty) {
              update(variants, false);
              produced = true;
            } else if (_looksPlayable(finalUrl)) {
              update([VideoStream(quality: 'LK21 ${sName.toUpperCase()}', url: finalUrl, server: sName, backup: false, customHeaders: {'Referer': vUrl, 'User-Agent': _ua})], false);
              produced = true;
            } else {
              failures.add('${sName.toUpperCase()}: unsupported player');
            }
          }
        } catch (err) {
          final label = (srv['name'] ?? 'server').toString().toUpperCase();
          failures.add('$label: ${_failureLabel(err)}');
        }
      }
    }

    final otherEmbeds = embeds.where((e) => !e.contains('videonode.de')).toList();
    for (final u in otherEmbeds) {
      final host = Uri.tryParse(u)?.host.toLowerCase() ?? 'unknown';
      if (host.contains('youtube') || host.contains('youtu.be')) continue;
      final variants = await _extractGenericVariants(u, host, _baseUrl);
      if (variants.isNotEmpty) {
        update(variants, false);
        produced = true;
      }
    }

    if (!produced && failures.isNotEmpty) {
      Logs.app.log("<LK21> all servers failed -> ${failures.join(' | ')}");
      if (!finished) emit([], true);
      throw Lk21Exception(
        Lk21ErrorKind.blocked,
        message: failures.join(' | '),
      );
    }

    if (!finished) emit([], true);
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    await getStreams(episodeUrl, update, dub: dub, metadata: metadata);
  }

  Future<Lk21PagedResult> getByYear(String y, {int page = 1}) => _paginate('/year/$y', page: page);
  Future<Lk21PagedResult> getByCountry(String c, {int page = 1}) => _paginate('/country/$c', page: page);
}
