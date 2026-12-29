import 'dart:convert';

import 'package:html/parser.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/dohHttpClient.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

class Animegg implements AnimeProvider {
  @override
  String get providerName => "AnimEgg";

  final baseUrl = "https://www.animegg.org";

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final url = "$baseUrl/search/auto/?q=${Uri.encodeQueryComponent(query)}";
    final res = await StreamResilience.get(
      url,
      headers: {'Referer': '$baseUrl/'},
      timeout: const Duration(seconds: 22),
      preferDoh: true,
    );
    if (res.statusCode != 200) return [];

    final decoded = jsonDecode(res.body);
    if (decoded is! List) return [];
    final List<Map<String, dynamic>> items = List.castFrom(decoded);

    final searchResults = <Map<String, String?>>[];

    for (final it in items) {
      final img = (it['thumbnailUrl']?.startsWith("//") ?? false) ? "https:${it['thumbnailUrl']}" : null;
      searchResults.add({
        'name': it['name'],
        'alias': (it['url']?.startsWith("/") ?? false) ? "$baseUrl${it['url']}" : "",
        'imageUrl': img,
      });
    }

    return searchResults;
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String aliasId, {bool dub = false}) async {
    final url = aliasId;

    final res = await StreamResilience.get(
      url,
      headers: {'Referer': '$baseUrl/'},
      timeout: const Duration(seconds: 22),
      preferDoh: true,
    );
    if (res.statusCode != 200) return [];

    final html = parse(res.body);

    final tab = html.getElementsByClassName("newmanga").firstOrNull;

    if (tab == null) {
      throw Exception("Couldnt find the episodes section.");
    }

    final List<Map<String, dynamic>> eps = [];

    for (int i = tab.children.length - 1; i >= 0; i--) {
      final elem = tab.children[i];
      final div = elem.children.firstOrNull;
      final a = div?.children.firstOrNull;

      if (div == null || a == null) {
        throw Exception("Couldnt find the element with the episode infos");
      }

      final title = div.getElementsByClassName("anititle").firstOrNull?.text.trim();
      final url = baseUrl + (a.attributes['href'] as String); // this line on hopes n dreams

      eps.add({
        'episodeNumber': tab.children.length - i,
        'episodeLink': url,
        'episodeTitle': title?.replaceAll("[Filler]", ""),
        'hasDub': div.querySelector(".btn-xs.btn-dubbed") != null,
        'isFiller': title?.startsWith("[Filler]") ?? false,
      });
    }

    return eps;
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    final watchPage = await StreamResilience.get(
      episodeId,
      headers: {'Referer': '$baseUrl/'},
      timeout: const Duration(seconds: 22),
      preferDoh: true,
    );
    if (watchPage.statusCode != 200) {
      update([], true);
      throw Exception("AnimEgg returned HTTP ${watchPage.statusCode}");
    }

    final html = parse(watchPage.body);
    final videos = html.getElementById("videos");
    if (videos == null) {
      update([], true);
      throw Exception("Couldnt find streams!");
    }

    final seenUrls = <String>{};
    for (final elem in videos.children) {
      for (final item in elem.children) {
        final isSub = item.attributes['data-version'] == "subbed";
        if (dub != !isSub) continue;

        final id = item.attributes['data-id'];
        if (id == null || id.isEmpty) continue;
        final streamPageUrl = "$baseUrl/embed/$id";

        try {
          final streamRes = await StreamResilience.get(
            streamPageUrl,
            headers: {'Referer': episodeId},
            timeout: const Duration(seconds: 22),
            preferDoh: true,
          );
          if (streamRes.statusCode != 200) continue;
          final streamHtml = parse(streamRes.body);

          for (final script in streamHtml.querySelectorAll('script')) {
            final body = script.innerHtml;
            final match = RegExp(r"var\s+videoSources\s*=\s*(\[[\s\S]*?\]);", multiLine: true).firstMatch(body);
            if (match == null) continue;

            final raw = match.group(1)!;
            final cleaned = raw
                .replaceAllMapped(RegExp(r'([{,\s])(\w+)\s*:'), (m) => '${m[1]}"${m[2]}":')
                .replaceAll("'", '"');
            final decoded = jsonDecode(cleaned);
            if (decoded is! List) break;

            final emitted = <VideoStream>[];
            for (final e in decoded.whereType<Map>()) {
              final rawFile = e['file']?.toString().trim() ?? '';
              if (rawFile.isEmpty) continue;
              var resolvedUrl = rawFile.startsWith('http')
                  ? rawFile
                  : (rawFile.startsWith('//') ? 'https:$rawFile' : '$baseUrl$rawFile');
              final streamHeaders = {
                'User-Agent': StreamResilience.defaultUserAgent,
                'Referer': streamPageUrl,
              };
              if (resolvedUrl.contains('animegg.org/play/')) {
                try {
                  final direct = await DohHttpClient.resolveRedirect(
                    Uri.parse(resolvedUrl),
                    streamHeaders,
                  ).timeout(const Duration(seconds: 20));
                  if (direct != null && direct.startsWith('http')) {
                    resolvedUrl = direct;
                  }
                } catch (_) {}
              }
              if (!seenUrls.add(resolvedUrl)) continue;
              emitted.add(VideoStream(
                quality: e['label']?.toString() ?? 'HD',
                url: resolvedUrl,
                server: "AnimEgg",
                backup: e['isBk'] == true,
                customHeaders: streamHeaders,
              ));
            }
            if (emitted.isNotEmpty) update(emitted, false);
            break;
          }
        } catch (_) {}
      }
    }

    update([], true);
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) {
    throw UnimplementedError();
  }
}
