import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:kumaanime/core/anime/extractors/blogger.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/metadataNormalizer.dart';
import 'package:kumaanime/core/app/logging.dart';

/// Live Indonesian Sub-Indo anime provider backed by AnimeIndo (`anime-indo.lol`).
/// Extracts verified direct MP4 (`B-TUBE`) and HLS m3u8 (`CEPAT`) streams.
class AnimeIndoProvider extends AnimeProvider implements AnimeLangSource {
  static const List<String> mirrors = [
    'https://anime-indo.lol',
  ];

  static String _activeBase = mirrors.first;

  @override
  String get providerName => 'AnimeIndo';

  @override
  String get playerSourceId => 'animeindo_inbuilt';

  @override
  String get watchedNamespace => 'id_animeindo';

  static Map<String, String> get _headers => const {
        'User-Agent': StreamResilience.defaultUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
      };

  String _absUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    return '$_activeBase${trimmed.startsWith('/') ? trimmed : '/$trimmed'}';
  }

  Future<String> _getHtml(String pathOrUrl) async {
    final url = _absUrl(pathOrUrl);
    final res = await StreamResilience.get(
      url,
      headers: _headers,
      timeout: const Duration(seconds: 15),
    );
    if (res.statusCode >= 200 &&
        res.statusCode < 300 &&
        !StreamResilience.isBlockedResponse(res.statusCode, res.body, url: url)) {
      return res.body;
    }
    throw Exception('AnimeIndo HTTP ${res.statusCode}');
  }

  String _slugFromAnimeHref(String href) {
    final clean = href.replaceAll(RegExp(r'^https?://[^/]+'), '');
    final m = RegExp(r'/anime/([^/?#]+)').firstMatch(clean);
    if (m != null) return m.group(1)!;
    final parts = clean.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? clean : parts.last;
  }

  List<SubIndoAnime> _parseListPage(Document doc) {
    final seen = <String>{};
    final out = <SubIndoAnime>[];

    for (final a in doc.querySelectorAll('a[href*="/anime/"]')) {
      final href = a.attributes['href']?.trim() ?? '';
      if (href.isEmpty) continue;
      final slug = _slugFromAnimeHref(href);
      if (slug.isEmpty) continue;

      final img = a.querySelector('img') ?? a.parent?.querySelector('img');
      final poster = img != null
          ? _absUrl(img.attributes['data-original'] ??
              img.attributes['data-src'] ??
              img.attributes['src'] ??
              '')
          : '';

      final rawTitle = a.attributes['title'] ??
          a.querySelector('p, .title, h2, h3')?.text ??
          a.text;
      final title = MetadataNormalizer.cleanTitle(rawTitle);
      if (title.isEmpty) continue;

      if (!seen.add(slug)) {
        // Fill poster if earlier anchor was text-only
        if (poster.isNotEmpty) {
          final idx = out.indexWhere((e) => e.animeId == slug);
          if (idx >= 0 && out[idx].poster.isEmpty) {
            final cur = out[idx];
            out[idx] = SubIndoAnime(
              animeId: cur.animeId,
              title: cur.title,
              poster: poster,
              episodes: cur.episodes,
              score: cur.score,
              status: cur.status,
            );
          }
        }
        continue;
      }

      out.add(SubIndoAnime(
        animeId: slug,
        title: title,
        poster: poster,
      ));
    }

    return MetadataNormalizer.deduplicateAnime(out);
  }

  @override
  Future<SubIndoPagedResult> getOngoing({int page = 1}) async {
    final path = page <= 1 ? '/anime-list/' : '/page/$page/';
    final doc = html.parse(await _getHtml(path));
    final items = _parseListPage(doc);
    final hasNext = doc.querySelector('a[href*="/page/${page + 1}/"]') != null;
    return SubIndoPagedResult(items: items, hasNextPage: hasNext);
  }

  @override
  Future<SubIndoPagedResult> getCompleted({int page = 1}) =>
      getOngoing(page: page);

  @override
  Future<List<SubIndoGenre>> getGenres() async {
    final doc = html.parse(await _getHtml('/'));
    final seen = <String>{};
    final out = <SubIndoGenre>[];
    for (final a in doc.querySelectorAll('a[href*="/genres/"]')) {
      final href = a.attributes['href'] ?? '';
      final parts = href.split('/').where((p) => p.isNotEmpty).toList();
      final id = parts.isEmpty ? '' : parts.last;
      final label = a.text.trim();
      if (id.isNotEmpty && label.isNotEmpty && seen.add(id)) {
        out.add(SubIndoGenre(title: label, genreId: id));
      }
    }
    return out;
  }

  @override
  Future<SubIndoPagedResult> getByGenre(String genreId, {int page = 1}) async {
    final path =
        page <= 1 ? '/genres/$genreId/' : '/genres/$genreId/page/$page/';
    final doc = html.parse(await _getHtml(path));
    final items = _parseListPage(doc);
    final hasNext =
        doc.querySelector('a[href*="/page/${page + 1}/"]') != null;
    return SubIndoPagedResult(items: items, hasNextPage: hasNext);
  }

  @override
  Future<List<SubIndoAnime>> searchAnime(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final doc = html.parse(
      await _getHtml('/search/${Uri.encodeComponent(q)}/'),
    );
    return _parseListPage(doc);
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final items = await searchAnime(query);
    return items
        .map((a) => <String, String?>{
              'name': a.title,
              'imageUrl': a.poster,
              'alias': a.animeId,
            })
        .toList(growable: false);
  }

  @override
  Future<SubIndoAnimeDetail> getDetail(String animeId) async {
    final url = animeId.startsWith('http')
        ? animeId
        : '$_activeBase/anime/${animeId.replaceAll('/', '')}/';
    final doc = html.parse(await _getHtml(url));

    final title = MetadataNormalizer.cleanTitle(
      doc.querySelector('h1.title, h1')?.text ?? animeId,
    );
    final img = doc.querySelector('.detail img, img[src*="/img/"]');
    final poster = img != null
        ? _absUrl(img.attributes['data-original'] ??
            img.attributes['src'] ??
            '')
        : '';
    final synopsis = doc
        .querySelectorAll('.detail p, p')
        .map((p) => p.text.trim())
        .where((t) => t.length > 40)
        .take(3)
        .join('\n\n');

    final genres = <SubIndoGenre>[];
    for (final a in doc.querySelectorAll('a[href*="/genres/"]')) {
      final label = a.text.trim();
      final parts = (a.attributes['href'] ?? '')
          .split('/')
          .where((p) => p.isNotEmpty)
          .toList();
      if (label.isNotEmpty && parts.isNotEmpty) {
        genres.add(SubIndoGenre(title: label, genreId: parts.last));
      }
    }

    final episodes = <EpisodeDetails>[];
    final seen = <String>{};
    for (final a in doc.querySelectorAll('a[href*="episode"]')) {
      final href = _absUrl(a.attributes['href'] ?? '');
      if (href.isEmpty || !seen.add(href)) continue;
      final epNum = _parseEpisodeNumber(a.text.trim(), href);
      episodes.add(EpisodeDetails(
        episodeLink: href,
        episodeNumber: epNum,
        episodeTitle: 'Episode $epNum',
        sourceId: playerSourceId,
        animeId: animeId,
        episodeId: href,
      ));
    }

    episodes.sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));

    return SubIndoAnimeDetail(
      title: title,
      poster: poster,
      synopsis: synopsis,
      episodes: episodes.length.toString(),
      genres: genres,
      episodeList: episodes,
    );
  }

  int _parseEpisodeNumber(String text, String href) {
    final m1 = RegExp(r'\d+').firstMatch(text);
    if (m1 != null) return int.tryParse(m1.group(0)!) ?? 1;
    final m2 = RegExp(r'episode[-_]?(\d+)', caseSensitive: false).firstMatch(href);
    if (m2 != null) return int.tryParse(m2.group(1)!) ?? 1;
    return 1;
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(
    String aliasId, {
    bool dub = false,
  }) async {
    final detail = await getDetail(aliasId);
    return detail.episodeList.map((e) => e.toMap()).toList(growable: false);
  }

  @override
  Future<void> getStreams(
    String episodeId,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) async {
    try {
      final epUrl = _absUrl(episodeId);
      final body = await _getHtml(epUrl);
      final doc = html.parse(body);

      final servers = <(String name, String url)>[];
      final seen = <String>{};
      for (final a in doc.querySelectorAll('[data-video]')) {
        final raw = a.attributes['data-video']?.trim() ?? '';
        if (raw.isEmpty) continue;
        final url = _absUrl(raw);
        if (seen.add(url)) {
          final label = a.text.trim().isEmpty ? 'Server' : a.text.trim();
          servers.add((label, url));
        }
      }

      for (final iframe in doc.querySelectorAll('iframe[src]')) {
        final raw = iframe.attributes['src']?.trim() ?? '';
        if (raw.isEmpty) continue;
        final url = _absUrl(raw);
        if (seen.add(url)) {
          servers.add(('Default', url));
        }
      }

      final collected = <VideoStream>[];
      for (final (name, playerUrl) in servers) {
        final extracted = await _extractPlayer(playerUrl, name, epUrl);
        if (extracted.isNotEmpty) {
          collected.addAll(extracted);
          update(
            MetadataNormalizer.normalizeAndDeduplicateStreams(collected),
            false,
          );
        }
      }
    } catch (e) {
      Logs.app.log('<ANIMEINDO> getStreams failed for $episodeId: $e');
    } finally {
      update(const [], true);
    }
  }

  Future<List<VideoStream>> _extractPlayer(
    String playerUrl,
    String serverName,
    String epReferer,
  ) async {
    try {
      if (playerUrl.toLowerCase().contains('blogger.com/video.g')) {
        return await BloggerExtractor.extract(
          playerUrl,
          serverLabel: 'AnimeIndo $serverName',
          referer: epReferer,
        );
      }

      final res = await StreamResilience.get(
        playerUrl,
        headers: {
          ..._headers,
          'Referer': epReferer,
        },
        timeout: const Duration(seconds: 12),
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];
      final text = StreamResilience.unescapeUrl(res.body);

      final out = <VideoStream>[];
      final seen = <String>{};

      // 1. Direct m3u8 / mp4 links (e.g. CEPAT hls.xtwap.top/.../index.m3u8)
      final mediaRe = RegExp(
        r'''https?://[^"'<\s\\]+\.(?:m3u8|mp4)(?:\?[^"'<\s\\]*)?''',
        caseSensitive: false,
      );
      for (final m in mediaRe.allMatches(text)) {
        final url = m.group(0)!.trim();
        if (!seen.add(url)) continue;
        final isHls = url.toLowerCase().contains('.m3u8');
        out.add(VideoStream(
          quality: isHls ? 'Multi-Quality' : '720p',
          url: url,
          server: 'AnimeIndo $serverName',
          backup: false,
          customHeaders: {
            'User-Agent': StreamResilience.defaultUserAgent,
            'Referer': playerUrl,
          },
        ));
      }

      // 2. Direct googlevideo.com/videoplayback (e.g. B-TUBE)
      final gvRe = RegExp(
        r'''https?://[^"'<\s\\]*googlevideo\.com/videoplayback[^"'<\s\\]*''',
        caseSensitive: false,
      );
      for (final m in gvRe.allMatches(text)) {
        final url = m.group(0)!.trim();
        if (!seen.add(url)) continue;
        final itagMatch = RegExp(r'[?&]itag=(\d+)').firstMatch(url);
        final itag = int.tryParse(itagMatch?.group(1) ?? '');
        final quality = switch (itag) {
          37 => '1080p',
          22 => '720p',
          59 => '480p',
          18 => '360p',
          _ => '720p',
        };
        out.add(VideoStream(
          quality: quality,
          url: url,
          server: 'AnimeIndo $serverName',
          backup: false,
          customHeaders: {
            'User-Agent': StreamResilience.defaultUserAgent,
            'Referer': playerUrl,
          },
        ));
      }

      return out;
    } catch (e) {
      Logs.app.log('<ANIMEINDO> player extraction failed ($playerUrl): $e');
      return const [];
    }
  }

  @override
  Future<void> getDownloadSources(
    String episodeUrl,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) =>
      getStreams(episodeUrl, update, dub: dub, metadata: metadata);
}
