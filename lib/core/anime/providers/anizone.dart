import 'dart:convert';

import 'package:html/parser.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

class AniZone extends AnimeProvider {
  final baseUrl = "https://anizone.to";

  String _normalizeUrl(String raw) {
    final clean = StreamResilience.unescapeUrl(raw);
    if (clean.startsWith('http://anizone.to/')) {
      return clean.replaceFirst('http://', 'https://');
    }
    if (clean.startsWith('//')) return 'https:$clean';
    if (clean.startsWith('/')) return '$baseUrl$clean';
    return clean;
  }

  /// Decodes a JS single-quoted string literal embedded inside `JSON.parse('...')`
  /// in Alpine `x-data` attributes (where HTML entities were already decoded by
  /// `html.parse` or still contain `\u0022` / `\/` escapes).
  dynamic _decodeJsJsonParse(String jsLiteral) {
    final normalized = jsLiteral
        .replaceAll('&quot;', '"')
        .replaceAll('&#039;', "'")
        .replaceAll('&amp;', '&');
    // Evaluate JS string literal escapes by re-wrapping as a JSON double-quoted string.
    final escapedForJson = normalized
        .replaceAll(r"\'", "'")
        .replaceAll('"', r'\"');
    try {
      final unescapedJson = jsonDecode('"$escapedForJson"') as String;
      return jsonDecode(unescapedJson);
    } catch (_) {
      final fallback = normalized
          .replaceAll(r'\u0022', '"')
          .replaceAll(r'\/', '/')
          .replaceAll(r"\'", "'");
      return jsonDecode(fallback);
    }
  }

  String? _pickTitleFromMap(dynamic titleList, [dynamic mainTitle]) {
    if (mainTitle is String && mainTitle.trim().isNotEmpty) {
      return mainTitle.trim();
    }
    if (titleList is Map) {
      for (final key in ['1', '5', '8', '2']) {
        final v = titleList[key]?.toString().trim();
        if (v != null && v.isNotEmpty) return v;
      }
      for (final v in titleList.values) {
        final s = v?.toString().trim();
        if (s != null && s.isNotEmpty) return s;
      }
    }
    return null;
  }

  List<dynamic>? _extractAlpineItems(String htmlBody) {
    final doc = parse(htmlBody);
    for (final el in doc.querySelectorAll('[x-data]')) {
      final data = el.attributes['x-data'];
      if (data == null || !data.contains('items:')) continue;
      final match = RegExp(r"items\s*:\s*JSON\.parse\('((?:\\.|[^'])*)'\)", dotAll: true).firstMatch(data);
      if (match == null) continue;
      try {
        final decoded = _decodeJsJsonParse(match.group(1)!);
        if (decoded is List) return decoded;
      } catch (_) {}
    }
    return null;
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final url = "$baseUrl/anime?search=${Uri.encodeQueryComponent(query)}";
    final res = await StreamResilience.get(
      url,
      headers: {'Referer': '$baseUrl/'},
      timeout: const Duration(seconds: 15),
      preferDoh: false,
    );
    if (res.statusCode != 200) return [];

    final searchRes = <Map<String, String?>>[];
    final alpineItems = _extractAlpineItems(res.body);
    if (alpineItems != null && alpineItems.isNotEmpty) {
      for (final raw in alpineItems) {
        if (raw is! Map) continue;
        final title = _pickTitleFromMap(raw['title_list'], raw['main_title']);
        final rawUrl = raw['url']?.toString();
        final rawCover = raw['cover']?.toString();
        if (title == null || rawUrl == null || rawUrl.isEmpty) continue;
        searchRes.add({
          'name': title,
          'alias': _normalizeUrl(rawUrl),
          'imageUrl': rawCover != null && rawCover.isNotEmpty ? _normalizeUrl(rawCover) : null,
        });
      }
      return searchRes;
    }

    // Legacy DOM fallback
    final doc = parse(res.body);
    final grid = doc.querySelector("div.grid.grid-cols-1.gap-4");
    if (grid == null) return searchRes;
    for (final child in grid.children) {
      final divData = child.attributes['x-data'];
      final match = RegExp(r"JSON\.parse\('(.+?)'\)", dotAll: true).firstMatch(divData ?? "");
      if (match == null) continue;
      try {
        final title = _pickTitleFromMap(_decodeJsJsonParse(match.group(1)!));
        final href = child.querySelector("a")?.attributes['href'];
        final img = child.querySelector("img")?.attributes['src'];
        if (href == null || title == null) continue;
        searchRes.add({
          'name': title,
          'alias': _normalizeUrl(href),
          'imageUrl': img != null ? _normalizeUrl(img) : null,
        });
      } catch (_) {}
    }
    return searchRes;
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String aliasId, {bool dub = false}) async {
    final url = _normalizeUrl(aliasId);
    final res = await StreamResilience.get(
      url,
      headers: {'Referer': '$baseUrl/'},
      timeout: const Duration(seconds: 15),
      preferDoh: false,
    );
    if (res.statusCode != 200) return [];

    final epList = <Map<String, dynamic>>[];
    final alpineItems = _extractAlpineItems(res.body);
    if (alpineItems != null && alpineItems.isNotEmpty) {
      var idx = 1;
      for (final raw in alpineItems) {
        if (raw is! Map) continue;
        final rawUrl = raw['url']?.toString();
        if (rawUrl == null || rawUrl.isEmpty) continue;
        final slug = raw['slug']?.toString() ?? '';
        final epNum = int.tryParse(slug) ??
            int.tryParse(raw['number']?.toString() ?? '') ??
            idx;
        final title = _pickTitleFromMap(raw['title_list'], raw['title']);
        final thumb = raw['snapshot']?.toString() ?? raw['thumbnail']?.toString();
        epList.add({
          'episodeLink': _normalizeUrl(rawUrl),
          'episodeNumber': epNum,
          'thumbnail': thumb != null && thumb.isNotEmpty ? _normalizeUrl(thumb) : null,
          'episodeTitle': title,
          'isFiller': false,
          'hasDub': false,
        });
        idx++;
      }
      if (epList.isNotEmpty) {
        epList.sort((a, b) => (a['episodeNumber'] as int).compareTo(b['episodeNumber'] as int));
        return epList;
      }
    }

    // Legacy DOM fallback
    final doc = parse(res.body);
    final list = doc.querySelector("ul.grid.grid-cols-1")?.children;
    if (list == null) return [];
    var i = 1;
    for (final item in list) {
      final divData = item.attributes['x-data'];
      final match = RegExp(r"JSON\.parse\('(.+?)'\)", dotAll: true).firstMatch(divData ?? "");
      if (match == null) continue;
      try {
        final title = _pickTitleFromMap(_decodeJsJsonParse(match.group(1)!));
        final epLink = item.querySelector("a")?.attributes['href'];
        if (epLink == null) continue;
        final epImg = item.querySelector("img")?.attributes['src'];
        epList.add({
          'episodeLink': _normalizeUrl(epLink),
          'episodeNumber': i,
          'thumbnail': epImg,
          'episodeTitle': title,
          'isFiller': false,
          'hasDub': false,
        });
        i++;
      } catch (_) {}
    }
    return epList;
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream> p1, bool p2) update,
      {bool dub = false, String? metadata}) {
    throw UnimplementedError();
  }

  Map<String, String>? _pickBestSubtitle(List<dynamic> rawSubs) {
    final parsed = <Map<String, String>>[];
    for (final s in rawSubs) {
      if (s is! Map) continue;
      final file = s['file']?.toString().trim();
      if (file == null || file.isEmpty) continue;
      final lang = (s['language'] ?? s['srclang'] ?? '').toString().toLowerCase();
      final title = (s['title'] ?? '').toString().toLowerCase();
      final fmt = (s['format'] ?? s['data-type'] ?? (file.endsWith('.vtt') ? 'vtt' : 'ass')).toString().toLowerCase();
      final isDefault = s['default'] == true;
      parsed.add({
        'url': _normalizeUrl(file),
        'type': fmt,
        'lang': lang,
        'title': title,
        'default': isDefault ? '1' : '0',
      });
    }
    if (parsed.isEmpty) return null;

    return parsed.firstWhere(
          (s) => s['lang'] == 'id' || s['title']!.contains('indones'),
          orElse: () => parsed.firstWhere(
            (s) => s['lang'] == 'en' && s['default'] == '1',
            orElse: () => parsed.firstWhere(
              (s) => s['lang'] == 'en' || s['title']!.contains('english'),
              orElse: () => parsed.firstWhere(
                (s) => s['default'] == '1',
                orElse: () => parsed.first,
              ),
            ),
          ),
        );
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream> p1, bool p2) update,
      {bool dub = false, String? metadata}) async {
    final url = _normalizeUrl(episodeId);
    final res = await StreamResilience.get(
      url,
      headers: {'Referer': '$baseUrl/'},
      timeout: const Duration(seconds: 15),
      preferDoh: false,
    );
    if (res.statusCode != 200) {
      update([], true);
      throw Exception('AniZone returned HTTP ${res.statusCode}');
    }
    final doc = parse(res.body);

    final srcName =
        doc.querySelector(".flex.gap-2.relative.items-center.p-3.rounded-lg.text-white.bg-teal-600")?.text.trim() ??
            "AniZone";

    final streams = <VideoStream>[];

    // Current Alpine.js vidstackPlayer(JSON.parse('...')) format
    for (final el in doc.querySelectorAll('[x-data*="vidstackPlayer"]')) {
      final data = el.attributes['x-data'] ?? '';
      final match = RegExp(r"vidstackPlayer\(\s*JSON\.parse\('((?:\\.|[^'])*)'\)\s*\)", dotAll: true)
          .firstMatch(data);
      if (match == null) continue;
      try {
        final cfg = _decodeJsJsonParse(match.group(1)!);
        if (cfg is! Map) continue;
        final rawSrc = cfg['src']?.toString().trim();
        if (rawSrc == null || rawSrc.isEmpty) continue;
        final bestSub = _pickBestSubtitle(cfg['subtitles'] is List ? cfg['subtitles'] as List : const []);
        streams.add(VideoStream(
          quality: "multi-quality",
          url: _normalizeUrl(rawSrc),
          server: srcName,
          subtitle: bestSub?['url'],
          subtitleFormat: bestSub?['type'],
          backup: false,
          customHeaders: {
            'User-Agent': StreamResilience.defaultUserAgent,
            'Referer': '$baseUrl/',
            'Origin': baseUrl,
          },
        ));
      } catch (_) {}
    }

    // Legacy <media-player> fallback
    if (streams.isEmpty) {
      final mediaPlayer = doc.querySelector("media-player");
      final src = mediaPlayer?.attributes['src'];
      if (mediaPlayer != null && src != null && src.isNotEmpty) {
        final trackMaps = <Map<String, dynamic>>[];
        for (final track in mediaPlayer.querySelectorAll("track")) {
          if (track.attributes['kind'] != 'subtitles') continue;
          trackMaps.add({
            'file': track.attributes['src'],
            'language': track.attributes['srclang'],
            'format': track.attributes['data-type'] ?? 'vtt',
            'default': track.attributes.containsKey('default'),
          });
        }
        final bestSub = _pickBestSubtitle(trackMaps);
        streams.add(VideoStream(
          quality: "multi-quality",
          url: _normalizeUrl(src),
          server: srcName,
          subtitle: bestSub?['url'],
          subtitleFormat: bestSub?['type'],
          backup: false,
          customHeaders: {
            'User-Agent': StreamResilience.defaultUserAgent,
            'Referer': '$baseUrl/',
          },
        ));
      }
    }

    if (streams.isEmpty) {
      update([], true);
      throw Exception("Failed to resolve AniZone stream source");
    }

    update(streams, true);
  }

  @override
  String get providerName => "anizone";
}
