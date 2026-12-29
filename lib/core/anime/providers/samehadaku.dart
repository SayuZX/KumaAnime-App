import 'dart:convert';

import 'package:html/dom.dart';
import 'package:html/parser.dart' as html;
import 'package:kumaanime/core/anime/extractors/blogger.dart';
import 'package:kumaanime/core/anime/extractors/desustream.dart';
import 'package:kumaanime/core/anime/extractors/filedon.dart';
import 'package:kumaanime/core/anime/extractors/streamwish.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/metadataNormalizer.dart';
import 'package:kumaanime/core/app/logging.dart';

/// Live Indonesian Sub-Indo anime provider backed by Samehadaku (`samehadaku.li`).
class SamehadakuProvider extends AnimeProvider implements AnimeLangSource {
  static const List<String> mirrors = [
    'https://samehadaku.li',
  ];

  static String _activeBase = mirrors.first;

  @override
  String get providerName => 'Samehadaku';

  @override
  String get playerSourceId => 'samehadaku_inbuilt';

  @override
  String get watchedNamespace => 'id_samehadaku';

  static Map<String, String> get _headers => const {
        'User-Agent': StreamResilience.defaultUserAgent,
        'Accept':
            'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'id-ID,id;q=0.9,en-US;q=0.8,en;q=0.7',
      };

  Future<String> _getHtml(String pathOrUrl) async {
    final isAbs = pathOrUrl.startsWith('http://') ||
        pathOrUrl.startsWith('https://');
    if (isAbs) {
      final res = await StreamResilience.get(
        pathOrUrl,
        headers: _headers,
        timeout: const Duration(seconds: 15),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return res.body;
      }
      throw Exception('Samehadaku HTTP ${res.statusCode}');
    }

    Object? lastErr;
    final ordered = <String>[
      _activeBase,
      ...mirrors.where((m) => m != _activeBase),
    ];
    for (final base in ordered) {
      final url = '$base${pathOrUrl.startsWith('/') ? pathOrUrl : '/$pathOrUrl'}';
      try {
        final res = await StreamResilience.get(
          url,
          headers: _headers,
          timeout: const Duration(seconds: 15),
        );
        if (res.statusCode >= 200 &&
            res.statusCode < 300 &&
            !StreamResilience.isBlockedResponse(res.statusCode, res.body, url: url)) {
          _activeBase = base;
          return res.body;
        }
        lastErr = Exception('Samehadaku HTTP ${res.statusCode}');
      } catch (e) {
        lastErr = e;
      }
    }
    throw lastErr ?? Exception('Samehadaku unreachable');
  }

  String _extractSlug(String href) {
    final uri = Uri.tryParse(href);
    final segments = (uri?.pathSegments ?? const <String>[])
        .where((s) => s.isNotEmpty)
        .toList();
    if (segments.isEmpty) return href.trim();
    if (segments.first == 'anime' && segments.length > 1) {
      return segments[1];
    }
    return segments.last;
  }

  String _imgSrc(Element? img) {
    if (img == null) return '';
    return (img.attributes['data-lazy-src'] ??
            img.attributes['data-src'] ??
            img.attributes['src'] ??
            '')
        .trim();
  }

  List<SubIndoAnime> _parseCards(Document doc) {
    final seen = <String>{};
    final out = <SubIndoAnime>[];

    final selectors = [
      '.listupd article.bs',
      'article.bs',
      '.listupd .bsx',
      '.serieslist ul li',
    ];
    for (final sel in selectors) {
      final nodes = doc.querySelectorAll(sel);
      if (nodes.isEmpty) continue;
      for (final node in nodes) {
        final link = node.querySelector('a[href*="/anime/"]') ??
            node.querySelector('a[href]');
        final href = link?.attributes['href']?.trim() ?? '';
        if (href.isEmpty || !href.contains('/anime/')) continue;

        final slug = _extractSlug(href);
        if (slug.isEmpty || !seen.add(slug)) continue;

        final rawTitle = node.querySelector('.tt h2')?.text ??
            node.querySelector('h2')?.text ??
            node.querySelector('h4 a')?.text ??
            link?.attributes['title'] ??
            link?.text ??
            '';
        final title = MetadataNormalizer.cleanTitle(rawTitle);
        if (title.isEmpty) continue;

        final poster = _imgSrc(node.querySelector('img'));
        final ep = node.querySelector('.epx')?.text.trim();
        final score = node.querySelector('.numscore, .scr')?.text.trim();
        final status = node.querySelector('.status')?.text.trim();

        out.add(SubIndoAnime(
          animeId: slug,
          title: title,
          poster: poster,
          episodes: (ep?.isNotEmpty ?? false) ? ep : null,
          score: (score?.isNotEmpty ?? false) ? score : null,
          status: (status?.isNotEmpty ?? false) ? status : null,
        ));
      }
      if (out.isNotEmpty) break;
    }

    return MetadataNormalizer.deduplicateAnime(out);
  }

  @override
  Future<SubIndoPagedResult> getOngoing({int page = 1}) async {
    final path = page <= 1
        ? '/anime/?status=ongoing&order=update'
        : '/anime/?page=$page&status=ongoing&order=update';
    final doc = html.parse(await _getHtml(path));
    final items = _parseCards(doc);
    final hasNext = doc.querySelector('.hpage a.r, a.next.page-numbers') != null;
    return SubIndoPagedResult(items: items, hasNextPage: hasNext);
  }

  @override
  Future<SubIndoPagedResult> getCompleted({int page = 1}) async {
    final path = page <= 1
        ? '/anime/?status=completed&order=update'
        : '/anime/?page=$page&status=completed&order=update';
    final doc = html.parse(await _getHtml(path));
    final items = _parseCards(doc);
    final hasNext = doc.querySelector('.hpage a.r, a.next.page-numbers') != null;
    return SubIndoPagedResult(items: items, hasNextPage: hasNext);
  }

  @override
  Future<List<SubIndoGenre>> getGenres() async {
    final doc = html.parse(await _getHtml('/anime/'));
    final seen = <String>{};
    final genres = <SubIndoGenre>[];
    for (final a in doc.querySelectorAll('a[href*="/genres/"], input[name="genre[]"]')) {
      if (a.localName == 'input') {
        final id = a.attributes['value']?.trim() ?? '';
        final label = a.parent?.text.trim() ?? id;
        if (id.isNotEmpty && seen.add(id)) {
          genres.add(SubIndoGenre(title: label, genreId: id));
        }
      } else {
        final href = a.attributes['href'] ?? '';
        final id = _extractSlug(href);
        final label = a.text.trim();
        if (id.isNotEmpty && label.isNotEmpty && seen.add(id)) {
          genres.add(SubIndoGenre(title: label, genreId: id));
        }
      }
    }
    return genres;
  }

  @override
  Future<SubIndoPagedResult> getByGenre(String genreId, {int page = 1}) async {
    final path = page <= 1
        ? '/genres/$genreId/'
        : '/genres/$genreId/page/$page/';
    final doc = html.parse(await _getHtml(path));
    final items = _parseCards(doc);
    final hasNext = doc.querySelector('.hpage a.r, a.next.page-numbers') != null;
    return SubIndoPagedResult(items: items, hasNextPage: hasNext);
  }

  @override
  Future<List<SubIndoAnime>> searchAnime(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final doc = html.parse(await _getHtml('/?s=${Uri.encodeQueryComponent(q)}'));
    return _parseCards(doc);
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
      doc.querySelector('h1.entry-title')?.text ??
          doc.querySelector('h1')?.text ??
          animeId,
    );
    final poster = _imgSrc(
      doc.querySelector('.thumb img') ?? doc.querySelector('img.wp-post-image'),
    );
    final synopsis = doc
        .querySelectorAll('.entry-content p, .synp p')
        .map((p) => p.text.trim())
        .where((t) => t.isNotEmpty)
        .join('\n\n');

    final score = doc.querySelector('.rating strong')?.text.replaceAll('Rating', '').trim();

    String? status;
    String? type;
    String? duration;
    String? studios;
    String? aired;
    for (final span in doc.querySelectorAll('.spe span')) {
      final text = span.text.trim();
      final idx = text.indexOf(':');
      if (idx <= 0) continue;
      final key = text.substring(0, idx).trim().toLowerCase();
      final val = text.substring(idx + 1).trim();
      if (key.contains('status')) status = val;
      if (key.contains('type') || key.contains('tipe')) type = val;
      if (key.contains('duration') || key.contains('durasi')) duration = val;
      if (key.contains('studio')) studios = val;
      if (key.contains('released') || key.contains('rilis')) aired = val;
    }

    final genres = <SubIndoGenre>[];
    for (final a in doc.querySelectorAll('.genxed a')) {
      final label = a.text.trim();
      final id = _extractSlug(a.attributes['href'] ?? label);
      if (label.isNotEmpty) genres.add(SubIndoGenre(title: label, genreId: id));
    }

    final episodes = <EpisodeDetails>[];
    final seenLinks = <String>{};
    for (final li in doc.querySelectorAll('.eplister ul li')) {
      final a = li.querySelector('a');
      final href = a?.attributes['href']?.trim() ?? '';
      if (href.isEmpty || !seenLinks.add(href)) continue;

      final numText = li.querySelector('.epl-num')?.text.trim() ?? '';
      final titleText = li.querySelector('.epl-title')?.text.trim() ?? '';
      final parsedNum = _parseEpisodeNum(numText, href);
      episodes.add(EpisodeDetails(
        episodeLink: href,
        episodeNumber: parsedNum,
        episodeTitle: titleText.isNotEmpty ? titleText : 'Episode $parsedNum',
        sourceId: playerSourceId,
        animeId: animeId,
        episodeId: href,
      ));
    }

    episodes.sort((a, b) => a.episodeNumber.compareTo(b.episodeNumber));

    return SubIndoAnimeDetail(
      title: title,
      score: score,
      type: type,
      status: status,
      episodes: episodes.length.toString(),
      duration: duration,
      aired: aired,
      studios: studios,
      poster: poster,
      synopsis: synopsis,
      genres: genres,
      episodeList: episodes,
    );
  }

  int _parseEpisodeNum(String numText, String href) {
    final m1 = RegExp(r'\d+').firstMatch(numText);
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
      final epUrl = episodeId.startsWith('http')
          ? episodeId
          : '$_activeBase/${episodeId.replaceFirst(RegExp(r'^/+'), '')}';
      final body = await _getHtml(epUrl);
      final doc = html.parse(body);

      final embedCandidates = <(String label, String url)>[];
      final seenEmbeds = <String>{};

      void addEmbed(String label, String raw) {
        final clean = StreamResilience.unescapeUrl(raw).trim();
        if (clean.isEmpty) return;
        final abs = clean.startsWith('//') ? 'https:$clean' : clean;
        if (!abs.startsWith('http')) return;
        if (seenEmbeds.add(abs)) {
          embedCandidates.add((label.trim().isEmpty ? 'Server' : label.trim(), abs));
        }
      }

      // 1. Direct iframe embeds
      for (final iframe in doc.querySelectorAll('iframe[src], iframe[data-src]')) {
        final src = iframe.attributes['src'] ?? iframe.attributes['data-src'] ?? '';
        addEmbed('Default', src);
      }

      // 2. Base64-encoded mirror <select class="mirror"> options
      for (final opt in doc.querySelectorAll('select.mirror option, select option')) {
        final val = opt.attributes['value']?.trim() ?? '';
        if (val.length < 16) continue;
        try {
          final decoded = utf8.decode(base64Decode(base64.normalize(val)));
          final srcMatch = RegExp(r'src=["\x27]([^"\x27]+)["\x27]', caseSensitive: false)
              .firstMatch(decoded);
          if (srcMatch != null) {
            addEmbed(opt.text.trim(), srcMatch.group(1)!);
          }
        } catch (_) {}
      }

      final allStreams = <VideoStream>[];
      for (final (label, embedUrl) in embedCandidates) {
        final extracted = await _extractEmbed(embedUrl, label, epUrl);
        if (extracted.isNotEmpty) {
          allStreams.addAll(extracted);
          update(
            MetadataNormalizer.normalizeAndDeduplicateStreams(allStreams),
            false,
          );
        }
      }
    } catch (e) {
      Logs.app.log('<SAMEHADAKU> getStreams failed for $episodeId: $e');
    } finally {
      update(const [], true);
    }
  }

  Future<List<VideoStream>> _extractEmbed(
    String embedUrl,
    String label,
    String referer,
  ) async {
    final lower = embedUrl.toLowerCase();
    try {
      if (lower.contains('blogger.com/video.g')) {
        return await BloggerExtractor.extract(
          embedUrl,
          serverLabel: 'Samehadaku $label',
          referer: referer,
        );
      }
      if (lower.contains('filedon.co')) {
        final streams = await FiledonExtractor().extract(embedUrl);
        return streams;
      }
      if (lower.contains('desustream') || lower.contains('odvidhide')) {
        final streams = await DesuStream().extract(embedUrl);
        return streams;
      }
      if (lower.contains('streamwish') ||
          lower.contains('wishembed') ||
          lower.contains('filelions')) {
        final streams = await StreamWish().extract(embedUrl);
        return streams;
      }
      if (StreamResilience.isLikelyPlayableUrl(embedUrl)) {
        return [
          VideoStream(
            quality: '720p',
            url: embedUrl,
            server: 'Samehadaku $label',
            backup: false,
            customHeaders: {
              'User-Agent': StreamResilience.defaultUserAgent,
              'Referer': referer,
            },
          ),
        ];
      }
    } catch (e) {
      Logs.app.log('<SAMEHADAKU> embed extraction failed ($embedUrl): $e');
    }
    return const [];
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
