import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:js_unpack/js_unpack.dart';

import 'package:kumaanime/core/anime/extractors/pencuriExtractors.dart' as pencuri_ext;
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/cyberfortTypes.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/env.dart';
import 'package:kumaanime/core/app/logging.dart';

enum CyberfortCategory { featured, latest, popular, rating, release }

class CyberfortProvider extends AnimeProvider {
  static const sourceId = 'cyberfort';

  static const _defaultBase = 'https://cyberfortsoftware.com';
  static const _defaultMirrors = ['https://cyberfortsoftware.com'];

  static const _ua =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36';

  static const _headers = {
    'User-Agent': _ua,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
    'Accept-Language': 'id,en;q=0.9',
  };

  static const _requestTimeout = Duration(seconds: 20);
  static const _embedTimeout = Duration(seconds: 25);
  static const _posterTimeout = Duration(seconds: 12);
  static const int _posterBatchSize = 15;

  static const _adultSlugs = {'adult', 'semi', 'semi-korea', 'semi-filipina', 'semi-japan', 'dewasa'};

  static const _pseudoGenres = {'slider', 'recommended', 'box-office', 'series', 'adult', 'movie', 'tv-show'};

  static String? _siteOrigin;

  bool allowAdult = false;

  String get _configuredBase {
    final env = KumaAnimeEnvironment.cyberfortBaseUrl;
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
  String get providerName => 'cyberfort';

  String get playerSourceId => 'cyberfort_inbuilt';

  String get watchedNamespace => 'cyberfort';

  static String categoryPath(CyberfortCategory category) {
    switch (category) {
      case CyberfortCategory.featured:
        return '/category/slider';
      case CyberfortCategory.latest:
        return '';
      case CyberfortCategory.popular:
        return '/category/recommended';
      case CyberfortCategory.rating:
        return '/category/box-office';
      case CyberfortCategory.release:
        return '/tv';
    }
  }

  bool _isBlockPage(String body, String finalUrl) {
    final low = finalUrl.toLowerCase();
    if (low.contains('internet-positif') || low.contains('internetpositif') || low.contains('trustpositif')) {
      return true;
    }
    return body.contains('internet-positif.info') || body.contains('TRUST+ Positif');
  }

  bool _isChallenge(int status, String body) {
    if (status == 429) return true;
    if (status != 403 && status != 503) return false;
    return body.contains('<title>Just a moment') || body.contains('cf-browser-verification');
  }

  CyberfortException _wrapError(Object e, String url) {
    if (e is CyberfortException) return e;
    if (e is TimeoutException) return CyberfortException(CyberfortErrorKind.timeout, url: url);
    if (e is SocketException || e is http.ClientException || e is HandshakeException) {
      return CyberfortException(CyberfortErrorKind.network, url: url, message: e.toString());
    }
    if (e is FormatException) {
      return CyberfortException(CyberfortErrorKind.invalidResponse, url: url, message: e.message);
    }
    return CyberfortException(CyberfortErrorKind.network, url: url, message: e.toString());
  }

  Future<http.Response> _fetch(String url, {Map<String, String>? headers}) async {
    try {
      return await StreamResilience.get(
        url,
        headers: {..._headers, ...?headers},
        timeout: _requestTimeout,
        maxAttempts: 3,
        preferDoh: true,
      );
    } catch (e) {
      throw _wrapError(e, url);
    }
  }

  void _learnSite(Document doc) {
    final og = doc.querySelector('meta[property="og:url"]')?.attributes['content'];
    final uri = og == null ? null : Uri.tryParse(og.trim());
    if (uri != null && uri.hasScheme && uri.host.isNotEmpty && uri.host.contains('cyberfort')) {
      _siteOrigin = '${uri.scheme}://${uri.host}';
    }
  }

  Future<(Document, String)> _getDocWithFallback(String path) async {
    CyberfortException? lastError;
    final bases = path.startsWith('http') ? [''] : _allBases;
    for (final base in bases) {
      final url = path.startsWith('http') ? path : '$base$path';
      try {
        final res = await _fetch(url);
        final body = res.body;
        if (_isBlockPage(body, url)) {
          lastError = CyberfortException(CyberfortErrorKind.blocked,
              statusCode: res.statusCode, url: url, message: 'ISP block page');
          continue;
        }
        if (_isChallenge(res.statusCode, body)) {
          lastError = CyberfortException(CyberfortErrorKind.blocked, statusCode: res.statusCode, url: url);
          continue;
        }
        if (res.statusCode == 404) {
          throw CyberfortException(CyberfortErrorKind.notFound, statusCode: 404, url: url);
        }
        if (res.statusCode != 200) {
          lastError = CyberfortException(CyberfortErrorKind.http, statusCode: res.statusCode, url: url);
          continue;
        }
        if (body.length <= 800) {
          lastError = CyberfortException(CyberfortErrorKind.invalidResponse,
              statusCode: 200, url: url, message: 'body too short');
          continue;
        }
        final doc = html.parse(body);
        _learnSite(doc);
        return (doc, _siteOrigin ?? (base.isEmpty ? _baseUrl : base));
      } on CyberfortException catch (e) {
        if (e.kind == CyberfortErrorKind.notFound) rethrow;
        lastError = e;
      } catch (e) {
        lastError = _wrapError(e, url);
      }
    }
    throw lastError ?? const CyberfortException(CyberfortErrorKind.network, message: 'cyberfort unreachable');
  }

  String? _clean(String? s) {
    if (s == null) return null;
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.isEmpty ? null : t;
  }

  String _absUrl(String? href, {String? baseOverride}) {
    final base = baseOverride ?? _baseUrl;
    if (href == null || href.isEmpty) return '';
    if (href.startsWith('http')) return href;
    if (href.startsWith('//')) return 'https:$href';
    if (href.startsWith('/')) return '$base$href';
    return '$base/$href';
  }

  String _slugOf(String? href) {
    if (href == null || href.isEmpty) return '';
    try {
      final segs = Uri.parse(href).pathSegments.where((e) => e.isNotEmpty).toList();
      if (segs.isEmpty) return '';
      return segs.join('/');
    } catch (_) {
      return '';
    }
  }

  String _stripNoise(String title) {
    var t = title.replaceAll(RegExp(r'\s*Sub\s*Indo\s*$', caseSensitive: false), '');
    t = t.replaceAll(RegExp(r'\s*Nonton\s+', caseSensitive: false), ' ');
    return t.trim();
  }

  int? _yearOf(String title, String? iso) {
    final ranged = RegExp(r'\((\d{4})\s*[-–]\s*\d{4}\)').firstMatch(title);
    if (ranged != null) return int.tryParse(ranged.group(1)!);
    final single = RegExp(r'\((19|20)(\d{2})\)').firstMatch(title);
    if (single != null) return int.tryParse('${single.group(1)}${single.group(2)}');
    if (iso != null && iso.length >= 4) return int.tryParse(iso.substring(0, 4));
    return null;
  }

  String _stripYear(String title) =>
      title.replaceFirst(RegExp(r'\s*\((19|20)\d{2}(\s*[-–]\s*(19|20)\d{2})?\)\s*$'), '').trim();

  bool _isEpisodeLink(String href) => href.contains('/eps/');

  String _dropMarkup(String text) {
    var t = text.replaceAll(RegExp(r'<[^>]*>'), ' ');
    t = t.replaceAll(RegExp(r'data:[a-z/+]+;base64,[A-Za-z0-9+/=]+', caseSensitive: false), ' ');
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  void _stripNonContent(Element scope) {
    for (final e in scope.querySelectorAll('noscript, script, style, ins, .code-block, .gmr-embed-responsive')) {
      e.remove();
    }
  }

  bool _usablePoster(String? url) {
    if (url == null) return false;
    final u = url.trim();
    if (u.isEmpty || u.startsWith('data:')) return false;
    return RegExp(r'\.(jpe?g|png|webp)(\?|$)', caseSensitive: false).hasMatch(u);
  }

  bool _servedBySite(String url, String base) {
    try {
      final host = Uri.parse(url).host.toLowerCase();
      if (host.isEmpty) return true;
      final siteHost = Uri.parse(base).host.toLowerCase();
      return host == siteHost;
    } catch (_) {
      return false;
    }
  }

  String _largestInSrcset(String srcset) {
    var bestUrl = '';
    var bestWidth = -1;
    for (final part in srcset.split(',')) {
      final bits = part.trim().split(RegExp(r'\s+'));
      if (bits.isEmpty || bits.first.isEmpty) continue;
      final w = bits.length > 1 ? int.tryParse(bits[1].replaceAll(RegExp(r'[^0-9]'), '')) ?? 0 : 0;
      if (w > bestWidth) {
        bestWidth = w;
        bestUrl = bits.first;
      }
    }
    return bestUrl;
  }

  String _posterFrom(Element? scope, String base) {
    if (scope == null) return '';
    for (final img in scope.querySelectorAll('img')) {
      final candidates = <String?>[
        _largestInSrcset(img.attributes['data-srcset'] ?? img.attributes['srcset'] ?? ''),
        img.attributes['data-src'],
        img.attributes['data-lazy-src'],
        img.attributes['src'],
      ];
      for (final c in candidates) {
        if (!_usablePoster(c)) continue;
        final abs = _absUrl(c!.trim(), baseOverride: base);
        if (_servedBySite(abs, base)) return abs;
      }
    }
    return '';
  }

  CyberfortEntry? _parseCard(Element a, String base) {
    final titleEl = a.querySelector('.entry-title a') ?? a.querySelector('h2 a') ?? a.querySelector('h1 a');
    final href = titleEl?.attributes['href'];
    if (titleEl == null || href == null || href.isEmpty) return null;

    final rawTitle = _clean(titleEl.text) ?? '';
    if (rawTitle.isEmpty) return null;

    final on = a.querySelector('.gmr-movie-on');
    final catSlugs = <String>[];
    final genres = <String>[];
    for (final g in on?.querySelectorAll('a[rel="category tag"]') ?? const <Element>[]) {
      final slug = Uri.parse(g.attributes['href'] ?? '').pathSegments.where((e) => e.isNotEmpty).toList();
      final id = slug.isEmpty ? '' : slug.last;
      if (id.isNotEmpty) catSlugs.add(id.toLowerCase());
      final label = _clean(g.text);
      if (label != null && !_pseudoGenres.contains(id.toLowerCase())) genres.add(label);
    }

    final countries = <String>[];
    for (final c in on?.querySelectorAll('[itemprop="contentLocation"] a') ?? const <Element>[]) {
      final label = _clean(c.text);
      if (label != null) countries.add(label);
      final segs = Uri.parse(c.attributes['href'] ?? '').pathSegments.where((e) => e.isNotEmpty).toList();
      if (segs.isNotEmpty) catSlugs.add(segs.last.toLowerCase());
    }

    final isAdult = catSlugs.any(_adultSlugs.contains) ||
        RegExp(r'^\[[A-Z]{2,6}-\d{3,5}\]').hasMatch(rawTitle);

    final directors = <String>[];
    for (final d in a.querySelectorAll('[itemprop="director"] a')) {
      final label = _clean(d.text);
      if (label != null) directors.add(label);
    }

    final timeEl = a.querySelector('time[itemprop="dateCreated"]');
    final epsText = _clean(a.querySelector('.gmr-numbeps span')?.text);
    final typeText = _clean(a.querySelector('.gmr-posttype-item')?.text);
    final watch = a.querySelector('.gmr-watch-movie a')?.attributes['href'];

    final cleanTitle = _stripNoise(rawTitle);

    return CyberfortEntry(
      postId: (a.attributes['id'] ?? '').replaceFirst('post-', ''),
      slug: _slugOf(href),
      title: cleanTitle,
      year: _yearOf(cleanTitle, timeEl?.attributes['datetime']),
      rating: cyberfortDouble(_clean(a.querySelector('.gmr-rating-item')?.text)),
      episodes: epsText == null ? null : int.tryParse(epsText),
      type: typeText ?? (href.contains('/tv/') ? 'TV Show' : 'Movie'),
      duration: _clean(a.querySelector('.gmr-duration-item')?.text),
      genres: genres,
      countries: countries,
      releaseText: _clean(timeEl?.text),
      releaseIso: timeEl?.attributes['datetime'],
      directors: directors,
      watchUrl: _absUrl(watch ?? href, baseOverride: base),
      isAdult: isAdult,
    );
  }

  Lk21Film _toFilm(CyberfortEntry e, {String poster = ''}) => Lk21Film(
        filmId: e.slug,
        title: _stripYear(e.title),
        poster: poster,
        quality: e.type,
        rating: e.rating,
        year: e.year,
        duration: e.duration ?? (e.episodes != null ? 'Eps: ${e.episodes}' : null),
        genres: e.genres,
        type: e.isSeries ? 'series' : 'movie',
        source: sourceId,
      );

  List<CyberfortEntry> parseEntries(Document doc, {String? baseUsed}) {
    final base = baseUsed ?? _baseUrl;
    final out = <CyberfortEntry>[];
    final seen = <String>{};
    for (final a in doc.querySelectorAll('article')) {
      if (a.querySelector('.entry-title') == null) continue;
      final entry = _parseCard(a, base);
      if (entry == null) continue;
      if (entry.slug.isEmpty || _isEpisodeLink(entry.watchUrl)) continue;
      if (!allowAdult && entry.isAdult) continue;
      if (!seen.add(entry.slug)) continue;
      out.add(entry);
    }
    return out;
  }

  String? _firstImageIn(String htmlFragment, String base) {
    for (final m in RegExp(r'''(?:data-src|src)=["'](https?://[^"']+?\.(?:jpe?g|png|webp))["']''', caseSensitive: false)
        .allMatches(htmlFragment)) {
      final url = m.group(1)!;
      if (url.startsWith('data:')) continue;
      if (_servedBySite(url, base)) return url;
    }
    return null;
  }

  Future<Map<String, String>> _lookupPosters(List<CyberfortEntry> entries, String base) async {
    final byType = <String, List<String>>{};
    final slugToPath = <String, String>{};
    for (final e in entries) {
      final segs = e.slug.split('/').where((s) => s.isNotEmpty).toList();
      if (segs.isEmpty) continue;
      final leaf = segs.last;
      final type = segs.length > 1 && segs.first == 'tv' ? 'tv' : 'posts';
      byType.putIfAbsent(type, () => []).add(leaf);
      slugToPath[leaf] = e.slug;
    }

    final out = <String, String>{};
    for (final entry in byType.entries) {
      final slugs = entry.value.toSet().toList();
      for (var i = 0; i < slugs.length; i += _posterBatchSize) {
        final chunk = slugs.skip(i).take(_posterBatchSize).toList();
        final url = '$base/wp-json/wp/v2/${entry.key}'
            '?slug=${chunk.map(Uri.encodeQueryComponent).join(',')}'
            '&per_page=${chunk.length}&_fields=slug,content';
        try {
          final res = await StreamResilience.get(
            url,
            headers: {..._headers, 'Accept': 'application/json'},
            timeout: _posterTimeout,
            maxAttempts: 2,
            preferDoh: true,
          );
          if (res.statusCode != 200) continue;
          final decoded = jsonDecode(res.body);
          if (decoded is! List) continue;
          for (final row in decoded.whereType<Map>()) {
            final slug = cyberfortString(row['slug']);
            final content = row['content'];
            final rendered = content is Map ? cyberfortString(content['rendered']) : '';
            if (slug.isEmpty || rendered.isEmpty) continue;
            final img = _firstImageIn(rendered, base);
            final path = slugToPath[slug];
            if (img != null && path != null) out[path] = img;
          }
        } catch (e) {
          Logs.app.log('<CYBERFORT> poster lookup failed: $e');
        }
      }
    }
    return out;
  }

  int? _lastPageOf(Document doc) {
    var last = 0;
    for (final p in doc.querySelectorAll('.page-numbers')) {
      final n = cyberfortInt(_clean(p.text));
      if (n != null && n > last) last = n;
    }
    return last == 0 ? null : last;
  }

  String _pagePath(String path, int page) {
    final clean = path.replaceAll(RegExp(r'/+$'), '');
    if (page <= 1) return clean.isEmpty ? '/' : '$clean/';
    return '$clean/page/$page/';
  }

  Future<List<Lk21Film>> _toFilms(List<CyberfortEntry> entries, String base) async {
    if (entries.isEmpty) return const [];
    var posters = const <String, String>{};
    try {
      posters = await _lookupPosters(entries, base);
    } catch (e) {
      Logs.app.log('<CYBERFORT> poster enrichment skipped: $e');
    }
    return entries.map((e) => _toFilm(e, poster: posters[e.slug] ?? '')).toList();
  }

  Future<Lk21PagedResult> _paginate(String path, {int page = 1, bool sortByRating = false}) async {
    final (doc, baseUsed) = await _getDocWithFallback(_pagePath(path, page));
    final entries = parseEntries(doc, baseUsed: baseUsed);
    final items = await _toFilms(entries, baseUsed);
    if (sortByRating) {
      items.sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0));
    }
    final last = _lastPageOf(doc);
    return Lk21PagedResult(
      items: items,
      hasNextPage: last == null ? items.isNotEmpty : page < last,
      page: page,
      lastPage: last,
    );
  }

  Future<List<CyberfortEntry>> getEntries(String path, {int page = 1}) async {
    final (doc, baseUsed) = await _getDocWithFallback(_pagePath(path, page));
    return parseEntries(doc, baseUsed: baseUsed);
  }

  Future<List<CyberfortEntry>> getCategoryEntries(CyberfortCategory category, {int page = 1}) =>
      getEntries(categoryPath(category), page: page);

  Future<Lk21PagedResult> getCategory(CyberfortCategory category, {int page = 1}) => _paginate(
        categoryPath(category),
        page: page,
        sortByRating: category == CyberfortCategory.rating,
      );

  Future<Lk21PagedResult> getFilmsByGenre(String genreId, {int page = 1}) =>
      _paginate('/category/$genreId', page: page);

  Future<Lk21PagedResult> getByCountry(String country, {int page = 1}) => _paginate('/country/$country', page: page);

  Future<Lk21PagedResult> getByYear(String year, {int page = 1}) => _paginate('/year/$year', page: page);

  Future<Lk21PagedResult> searchFilms(String query, {int page = 1}) async {
    final q = query.trim();
    if (q.isEmpty) return Lk21PagedResult(items: const [], hasNextPage: false, page: page);
    final suffix = '?s=${Uri.encodeQueryComponent(q)}';
    final path = page <= 1 ? '/$suffix' : '/page/$page/$suffix';
    final (doc, baseUsed) = await _getDocWithFallback(path);
    final items = await _toFilms(parseEntries(doc, baseUsed: baseUsed), baseUsed);
    final last = _lastPageOf(doc);
    return Lk21PagedResult(
      items: items,
      hasNextPage: last == null ? items.isNotEmpty : page < last,
      page: page,
      lastPage: last,
    );
  }

  Future<List<Lk21Genre>> getFilmGenres() async {
    final (doc, _) = await _getDocWithFallback('/');
    final out = <Lk21Genre>[];
    final seen = <String>{};
    for (final a in doc.querySelectorAll('a[href*="/category/"]')) {
      final segs = Uri.parse(a.attributes['href'] ?? '').pathSegments.where((e) => e.isNotEmpty).toList();
      if (segs.length < 2 || segs.first != 'category') continue;
      final id = segs[1].toLowerCase();
      if (_pseudoGenres.contains(id) || _adultSlugs.contains(id)) continue;
      final title = _clean(a.text);
      if (title == null || title.length > 30) continue;
      if (!seen.add(id)) continue;
      out.add(Lk21Genre(title: title, genreId: id));
    }
    out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }

  Future<List<Lk21Genre>> getCountries() async {
    final (doc, _) = await _getDocWithFallback('/');
    final out = <Lk21Genre>[];
    final seen = <String>{};
    for (final a in doc.querySelectorAll('a[href*="/country/"]')) {
      final segs = Uri.parse(a.attributes['href'] ?? '').pathSegments.where((e) => e.isNotEmpty).toList();
      if (segs.length < 2 || segs.first != 'country') continue;
      final id = segs[1].toLowerCase();
      if (_adultSlugs.contains(id) || id.startsWith('semi')) continue;
      final title = _clean(a.text);
      if (title == null || title.length > 30) continue;
      if (!seen.add(id)) continue;
      out.add(Lk21Genre(title: title, genreId: id));
    }
    out.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
    return out;
  }

  String? _moviedataValue(Document doc, List<String> labels) {
    for (final d in doc.querySelectorAll('.gmr-moviedata')) {
      final label = _clean(d.querySelector('strong')?.text)?.toLowerCase().replaceAll(':', '').trim();
      if (label == null || !labels.contains(label)) continue;
      final links = d.querySelectorAll('a').map((a) => _clean(a.text)).whereType<String>().toList();
      if (links.isNotEmpty) return links.join(', ');
      final whole = _clean(d.text) ?? '';
      final idx = whole.indexOf(':');
      return _clean(idx >= 0 ? whole.substring(idx + 1) : whole);
    }
    return null;
  }

  List<_CyberfortTab> _parseTabs(Document doc) {
    final out = <_CyberfortTab>[];
    final seen = <String>{};
    for (final a in doc.querySelectorAll('.muvipro-player-tabs a[href^="#"]')) {
      final tab = (a.attributes['href'] ?? '').replaceFirst('#', '').trim();
      if (tab.isEmpty || !seen.add(tab)) continue;
      out.add(_CyberfortTab(tab: tab, label: _clean(a.text) ?? 'Server ${out.length + 1}'));
    }
    return out;
  }

  Future<Lk21FilmDetail> getFilmDetail(String filmId) async {
    final id = filmId.replaceAll(RegExp(r'^/+|/+$'), '');
    if (id.isEmpty) throw const CyberfortException(CyberfortErrorKind.notFound, message: 'empty film id');
    final (doc, baseUsed) = await _getDocWithFallback('/$id/');

    final rawTitle = _clean(doc.querySelector('.gmr-movie-data-top h1.entry-title')?.text) ??
        _clean(doc.querySelector('h1.entry-title')?.text) ??
        id.split('/').last.replaceAll('-', ' ');
    final title = _stripYear(_stripNoise(rawTitle));

    final postId = _clean(doc.querySelector('#muvipro_player_content_id')?.attributes['data-id']) ?? '';
    final tabs = _parseTabs(doc);

    final content = doc.querySelector('.entry-content-single') ?? doc.querySelector('.entry-content');
    final poster = _posterFrom(content, baseUsed);
    if (content != null) _stripNonContent(content);

    var synopsis = (content?.querySelectorAll('p') ?? const <Element>[])
        .map((e) => _dropMarkup(_clean(e.text) ?? ''))
        .where((e) => e.length > 25)
        .toSet()
        .join('\n\n');
    if (synopsis.isEmpty && content != null) {
      synopsis = _dropMarkup(_clean(content.text) ?? '');
    }

    final genres = <Lk21Genre>[];
    final genreText = _moviedataValue(doc, ['genre']);
    for (final a in doc.querySelectorAll('.gmr-moviedata a[rel="category tag"]')) {
      final segs = Uri.parse(a.attributes['href'] ?? '').pathSegments.where((e) => e.isNotEmpty).toList();
      if (segs.length < 2) continue;
      final gid = segs[1].toLowerCase();
      if (_pseudoGenres.contains(gid)) continue;
      final label = _clean(a.text);
      if (label == null || genres.any((g) => g.genreId == gid)) continue;
      genres.add(Lk21Genre(title: label, genreId: gid));
    }

    final episodes = <EpisodeDetails>[];
    final seenEps = <String>{};
    for (final a in doc.querySelectorAll('.gmr-listseries a[href]')) {
      final href = a.attributes['href'] ?? '';
      if (!_isEpisodeLink(href)) continue;
      final label = _clean(a.text) ?? '';
      if (label.isEmpty || !seenEps.add(href)) continue;
      final num = RegExp(r'Eps\s*(\d+)', caseSensitive: false).firstMatch(label);
      episodes.add(EpisodeDetails(
        episodeLink: _absUrl(href, baseOverride: baseUsed),
        episodeNumber: num == null ? episodes.length + 1 : (int.tryParse(num.group(1)!) ?? episodes.length + 1),
        episodeTitle: label,
        metadata: jsonEncode({'base': baseUsed}),
      ));
    }

    final selfUrl = _absUrl('/$id/', baseOverride: baseUsed);
    if (episodes.isEmpty) {
      episodes.add(EpisodeDetails(
        episodeLink: selfUrl,
        episodeNumber: 1,
        episodeTitle: title,
        metadata: jsonEncode({
          'base': baseUsed,
          'postId': postId,
          'tabs': tabs.map((t) => t.toMap()).toList(),
        }),
      ));
    }

    final relatedEntries = <CyberfortEntry>[];
    final seenRelated = <String>{id};
    for (final art in doc.querySelectorAll('article')) {
      if (art.querySelector('.entry-title') == null) continue;
      final entry = _parseCard(art, baseUsed);
      if (entry == null || entry.slug.isEmpty || _isEpisodeLink(entry.watchUrl)) continue;
      if (!allowAdult && entry.isAdult) continue;
      if (!seenRelated.add(entry.slug)) continue;
      relatedEntries.add(entry);
    }
    final related = await _toFilms(relatedEntries, baseUsed);

    final ratingValue = cyberfortDouble(_clean(doc.querySelector('[itemprop="ratingValue"]')?.text));
    final votes = cyberfortInt(_clean(doc.querySelector('[itemprop="ratingCount"]')?.text));
    final releaseText = _clean(doc.querySelector('time[itemprop="dateCreated"]')?.text) ??
        _moviedataValue(doc, ['rilis', 'release']);

    final servers = <Lk21Server>[
      for (final t in tabs) Lk21Server(name: t.tab, label: t.label, url: '$selfUrl#${t.tab}'),
    ];

    return Lk21FilmDetail(
      filmId: id,
      title: title.isEmpty ? rawTitle : title,
      poster: poster,
      synopsis: synopsis,
      rating: ratingValue?.toStringAsFixed(1),
      votes: votes,
      duration: _moviedataValue(doc, ['durasi', 'duration']),
      quality: _moviedataValue(doc, ['kualitas', 'quality']),
      resolution: null,
      country: _moviedataValue(doc, ['negara', 'country']),
      year: (_yearOf(rawTitle, null) ?? cyberfortInt(_moviedataValue(doc, ['tahun', 'year'])))?.toString(),
      director: _moviedataValue(doc, ['direksi', 'sutradara', 'director']),
      cast: (_moviedataValue(doc, ['pemain', 'cast']) ?? '')
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList(),
      release: releaseText,
      trailerUrl: _clean(doc.querySelector('.gmr-trailer-popup')?.attributes['href']),
      genres: genres.isEmpty && genreText != null
          ? genreText
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .map((e) => Lk21Genre(title: e, genreId: e.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '-')))
              .toList()
          : genres,
      episodeList: episodes,
      embedUrls: const [],
      servers: servers,
      related: related,
      baseUrl: baseUsed,
    );
  }

  String streamMetadataFor(Lk21FilmDetail detail, {Lk21Server? only}) => jsonEncode({
        'base': detail.baseUrl,
        'tabs': (only == null ? detail.servers : [only]).map((s) => {'tab': s.name, 'label': s.label}).toList(),
      });

  Map<String, dynamic> _decodeMeta(String? metadata) {
    if (metadata == null || metadata.isEmpty) return {};
    try {
      final dec = jsonDecode(metadata);
      return dec is Map<String, dynamic> ? dec : {};
    } catch (_) {
      return {};
    }
  }

  Future<String?> _ajaxEmbed(String base, String postId, String tab, String referer) async {
    final url = '$base/wp-admin/admin-ajax.php';
    try {
      final res = await StreamResilience.post(
        url,
        headers: {
          ..._headers,
          'Content-Type': 'application/x-www-form-urlencoded; charset=UTF-8',
          'Referer': referer,
          'Origin': base,
          'X-Requested-With': 'XMLHttpRequest',
        },
        body: 'action=muvipro_player_content&tab=$tab&post_id=$postId',
        timeout: _requestTimeout,
        maxAttempts: 3,
        preferDoh: true,
      );
      if (res.statusCode != 200 || res.body.trim().isEmpty) return null;
      final frag = html.parse(res.body);
      final src = frag.querySelector('iframe[src]')?.attributes['src'];
      if (src == null || src.isEmpty) return null;
      return src.startsWith('//') ? 'https:$src' : src;
    } catch (e) {
      Logs.app.log('<CYBERFORT> ajax embed failed ($tab): $e');
      return null;
    }
  }

  String _hostLabel(String url) {
    try {
      final host = Uri.parse(url).host.replaceFirst(RegExp(r'^www\.'), '');
      final parts = host.split('.');
      if (parts.isEmpty) return 'server';
      return parts.first;
    } catch (_) {
      return 'server';
    }
  }

  bool _isHls(String url) {
    final low = url.toLowerCase();
    return low.contains('.m3u8') || (low.contains('/hls') && low.contains('master'));
  }

  int _streamRank(String url) {
    final low = url.toLowerCase();
    if (low.contains('.m3u8')) return 0;
    if (_isHls(low)) return 1;
    if (low.contains('.mp4')) return 2;
    return 3;
  }

  String? _pickSubtitle(String unpacked) {
    final tracks = RegExp(r'tracks\s*:\s*\[([\s\S]*?)\]').firstMatch(unpacked)?.group(1);
    if (tracks == null) return null;
    final entries = RegExp(r'\{[^}]*\}').allMatches(tracks).map((m) => m.group(0)!).toList();
    String? fallback;
    for (final e in entries) {
      if (!e.contains('captions')) continue;
      final file = RegExp(r'''file\s*:\s*["']([^"']+)["']''').firstMatch(e)?.group(1);
      if (file == null) continue;
      final label = RegExp(r'''label\s*:\s*["']([^"']*)["']''').firstMatch(e)?.group(1)?.toLowerCase() ?? '';
      if (label.contains('indo')) return file;
      fallback ??= file;
    }
    return fallback;
  }

  Map<String, String> _linksObject(String unpacked) {
    final body = RegExp(r'var\s+links\s*=\s*\{([\s\S]*?)\};').firstMatch(unpacked)?.group(1);
    if (body == null) return {};
    return Map.fromEntries(
      RegExp(r'"?(\w+)"?\s*:\s*"((?:\\.|[^"\\])*)"')
          .allMatches(body)
          .map((m) => MapEntry(m.group(1)!, m.group(2)!.replaceAll(r'\/', '/'))),
    );
  }

  bool _isSelfEmbedUrl(String candidate, String embedUrl) {
    try {
      final a = Uri.parse(candidate);
      final b = Uri.parse(embedUrl);
      return a.host == b.host && a.path == b.path;
    } catch (_) {
      return false;
    }
  }

  Future<List<VideoStream>> _extractEmbed(String embedUrl, String referer, {int depth = 0}) async {
    if (depth > 2) return [];
    final uri = Uri.parse(embedUrl);
    final host = uri.host.toLowerCase();

    // Hash-based redirects (e.g. idfl.seeks.cloud/#<file1>)
    if (host.contains('seeks.cloud') && uri.fragment.trim().isNotEmpty) {
      try {
        final file1 = uri.fragment.trim();
        final resolveUrl =
            '${uri.scheme}://${uri.host}/api/public/resolve?file1=${Uri.encodeQueryComponent(file1)}&host=${Uri.encodeQueryComponent(uri.host)}';
        final resolved = await StreamResilience.get(
          resolveUrl,
          headers: {
            'Referer': '${uri.scheme}://${uri.host}/',
            'X-Forwarded-Host': uri.host,
            'Accept': 'application/json',
          },
          timeout: const Duration(seconds: 12),
          maxAttempts: 2,
          preferDoh: true,
        );
        if (resolved.statusCode == 200) {
          final decoded = jsonDecode(resolved.body);
          final targetUrl = decoded is Map ? decoded['url']?.toString().trim() : null;
          if (targetUrl != null && targetUrl.startsWith('http')) {
            return await _extractEmbed(targetUrl, '${uri.scheme}://${uri.host}/', depth: depth + 1);
          }
        }
      } catch (e) {
        Logs.app.log('<CYBERFORT> seeks.cloud resolve failed for $embedUrl: $e');
      }
      return [];
    }

    if (host.contains('streamtape') || host.contains('tapecontent')) {
      try {
        final found = await pencuri_ext.extractStreamtape(embedUrl, 'streamtape').timeout(_embedTimeout);
        return found.where((s) => !RegExp(r'/e/[A-Za-z0-9]+/').hasMatch(s.url)).toList();
      } catch (e) {
        Logs.app.log('<CYBERFORT> streamtape extract failed for $embedUrl: $e');
        return [];
      }
    }
    try {
      final res = await StreamResilience.get(
        embedUrl,
        headers: {'User-Agent': _ua, 'Referer': referer, 'Accept-Language': 'id,en;q=0.9'},
        timeout: _embedTimeout,
        maxAttempts: 2,
        preferDoh: false,
      );
      if (res.statusCode != 200) return [];
      final body = res.body;

      var unpacked = '';
      if (RegExp(r'eval\(function\(p,a,c,k,e,[dr]\)').hasMatch(body)) {
        try {
          unpacked = JsUnpack(body).unpack();
        } catch (_) {
          unpacked = '';
        }
      }
      final haystack = unpacked.isEmpty ? body : '$unpacked\n$body';

      final links = _linksObject(haystack);
      final candidates = <String>[];

      final sourceExpr = RegExp(r'''sources\s*:\s*\[\s*\{\s*file\s*:\s*([^,\}]+)''').firstMatch(haystack)?.group(1);
      if (sourceExpr != null) {
        for (final part in sourceExpr.split('||')) {
          final key = part.trim().replaceAll(RegExp(r'^links\.'), '').replaceAll(RegExp(r'''["']'''), '');
          final resolved = links[key];
          if (resolved != null && resolved.startsWith('http')) candidates.add(resolved);
        }
      }
      for (final v in links.values) {
        if (v.startsWith('http') && (v.contains('.m3u8') || v.contains('.mp4'))) candidates.add(v);
      }
      for (final m in RegExp(r'''["']([^"']+\.m3u8[^"']*)["']''').allMatches(haystack)) {
        final u = m.group(1)!.replaceAll(r'\/', '/');
        if (u.startsWith('http')) candidates.add(u);
      }
      for (final m in RegExp(r'''["']([^"']+\.mp4[^"']*)["']''').allMatches(haystack)) {
        final u = m.group(1)!.replaceAll(r'\/', '/');
        if (u.startsWith('http') && !u.contains('googleusercontent')) candidates.add(u);
      }

      final seen = <String>{};
      final subtitle = _pickSubtitle(haystack);
      final label = _hostLabel(embedUrl);

      final ranked = candidates.where((u) => !_isSelfEmbedUrl(u, embedUrl)).where(seen.add).toList()
        ..sort((a, b) => _streamRank(a).compareTo(_streamRank(b)));

      final out = <VideoStream>[];
      for (final url in ranked) {
        out.add(VideoStream(
          quality: _isHls(url) ? 'multi-quality' : 'HD',
          url: url,
          server: label,
          backup: false,
          subtitle: subtitle,
          subtitleFormat: subtitle == null ? null : (subtitle.endsWith('.vtt') ? 'vtt' : 'srt'),
          customHeaders: {'Referer': embedUrl, 'Origin': 'https://$host', 'User-Agent': _ua},
        ));
        if (out.length >= 3) break;
      }
      return out;
    } catch (e) {
      Logs.app.log('<CYBERFORT> embed extract failed for $embedUrl: $e');
      return [];
    }
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    final meta = _decodeMeta(metadata);
    var base = cyberfortOptString(meta['base']) ?? _baseUrl;
    var postId = cyberfortOptString(meta['postId']) ?? '';
    var tabs = <_CyberfortTab>[
      for (final t in (meta['tabs'] is List ? meta['tabs'] as List : const []).whereType<Map>())
        _CyberfortTab(tab: cyberfortString(t['tab']), label: cyberfortString(t['label'])),
    ].where((t) => t.tab.isNotEmpty).toList();

    if (postId.isEmpty || tabs.isEmpty) {
      final (doc, baseUsed) = await _getDocWithFallback(episodeId);
      base = baseUsed;
      postId = _clean(doc.querySelector('#muvipro_player_content_id')?.attributes['data-id']) ?? '';
      tabs = _parseTabs(doc);
    }

    if (postId.isEmpty || tabs.isEmpty) {
      update([], true);
      throw CyberfortException(CyberfortErrorKind.invalidResponse, url: episodeId, message: 'no player on page');
    }

    final seen = <String>{};
    var produced = false;

    for (final tab in tabs) {
      final embed = await _ajaxEmbed(base, postId, tab.tab, episodeId);
      if (embed == null) continue;
      final streams = await _extractEmbed(embed, episodeId);
      final fresh = streams.where((s) => seen.add(s.url)).toList();
      if (fresh.isEmpty) {
        Logs.app.log('<CYBERFORT> ${tab.label} (${_hostLabel(embed)}) had no extractable stream');
        continue;
      }
      produced = true;
      update(fresh, false);
    }

    update([], true);
    if (!produced) {
      throw CyberfortException(CyberfortErrorKind.invalidResponse,
          url: episodeId, message: 'no playable stream on this source');
    }
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream>, bool) update,
          {bool dub = false, String? metadata}) =>
      getStreams(episodeUrl, update, dub: dub, metadata: metadata);

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final res = await searchFilms(query);
    return res.items.map((e) => {'name': e.title, 'image': e.poster, 'alias': e.filmId}).toList();
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String aliasId, {bool dub = false}) async {
    final detail = await getFilmDetail(aliasId);
    return detail.episodeList
        .map((e) => {'episode': e.episodeNumber, 'link': e.episodeLink, 'metadata': e.metadata})
        .toList();
  }
}

class _CyberfortTab {
  final String tab;
  final String label;

  const _CyberfortTab({required this.tab, required this.label});

  Map<String, String> toMap() => {'tab': tab, 'label': label};
}
