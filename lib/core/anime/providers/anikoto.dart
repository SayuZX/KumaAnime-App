import 'dart:convert';

import 'package:html/parser.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/anime/extractors/vidtube.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';

class Anikoto implements AnimeProvider {
  @override
  final String providerName = "Anikoto";

  static const List<String> _mirrors = [
    "https://anikototv.bz",
    "https://anikototv.to",
  ];

  static String _activeBase = _mirrors.first;

  Map<String, String> _ajaxHeaders(String base) => {
        "Referer": "$base/",
        "Origin": base,
        "X-Requested-With": "XMLHttpRequest",
        "Accept": "application/json, text/javascript, */*; q=0.01",
      };

  Future<http.Response> _getWithMirrors(String path, {bool ajax = true}) async {
    Object? lastError;
    final bases = path.startsWith('http')
        ? ['']
        : [_activeBase, ..._mirrors.where((m) => m != _activeBase)];

    for (final base in bases) {
      final url = path.startsWith('http') ? path : '$base$path';
      final effectiveBase = base.isEmpty ? _activeBase : base;
      try {
        final res = await StreamResilience.get(
          url,
          headers: ajax ? _ajaxHeaders(effectiveBase) : {'Referer': '$effectiveBase/'},
          timeout: const Duration(seconds: 15),
        );
        if (res.statusCode == 200 &&
            !StreamResilience.isBlockedResponse(res.statusCode, res.body, url: url)) {
          if (base.isNotEmpty) _activeBase = base;
          return res;
        }
        lastError = Exception('Anikoto HTTP ${res.statusCode} at $url');
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? Exception('Anikoto unreachable');
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final res = await _getWithMirrors(
      "/ajax/anime/search?keyword=${Uri.encodeQueryComponent(query)}",
      ajax: true,
    );
    final sr = <Map<String, String?>>[];
    final json = jsonDecode(res.body);
    final resultMap = json is Map ? json['result'] : null;
    final htmlString = resultMap is Map ? resultMap['html'] : null;

    if (htmlString is! String || htmlString.isEmpty) {
      return sr;
    }

    final doc = parse(htmlString);
    final items = doc.querySelector("div.scaff.items")?.children;
    if (items == null) return sr;

    for (final item in items) {
      final title = item.querySelector(".name.d-title")?.text.trim();
      final link = item.attributes['href'];
      final img = item.querySelector("img")?.attributes['src'];

      if (title != null && title.isNotEmpty && link != null && link.isNotEmpty) {
        sr.add({
          'name': title,
          'alias': link.startsWith('http') ? link : '$_activeBase$link',
          'imageUrl': img,
        });
      }
    }

    return sr;
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String aliasId, {bool dub = false}) async {
    final webRes = await _getWithMirrors(aliasId, ajax: false);
    final doc = parse(webRes.body);
    final id = doc.querySelector("div#watch-main")?.attributes['data-id']?.trim();

    if (id == null || id.isEmpty) {
      throw Exception("Failed to fetch anime episode link. No data-id found.");
    }

    final episodeListRes = await _getWithMirrors("/ajax/episode/list/$id?vrf=", ajax: true);
    final episodeListJson = jsonDecode(episodeListRes.body);
    final episodeListHtml = episodeListJson is Map ? episodeListJson['result'] : null;

    if (episodeListHtml is! String || episodeListHtml.isEmpty) {
      throw Exception("Failed to fetch episode list. No HTML found.");
    }

    final episodeListDoc = parse(episodeListHtml);
    final episodeItems = episodeListDoc.querySelector("div.episodes")?.children;
    if (episodeItems == null) {
      throw Exception("Failed to parse episode list. No episodes found.");
    }

    final episodes = <Map<String, dynamic>>[];

    for (final range in episodeItems) {
      for (final episode in range.children) {
        final title = episode.attributes['title']?.trim();
        final a = episode.querySelector("a");
        if (a == null) continue;

        final episodeId = a.attributes['data-ids']?.trim();
        final episodeLink = a.attributes['href'];
        final dataMal = a.attributes['data-mal']?.trim();
        final episodeNumber = a.attributes['data-num']?.trim();
        final dubAvailable = a.attributes['data-dub']?.trim() == '1';
        final isFiller = a.className.trim().contains('filler');

        if (episodeId != null && episodeId.isNotEmpty && episodeLink != null && episodeNumber != null) {
          episodes.add({
            'episodeLink': episodeId,
            'episodeNumber': int.tryParse(episodeNumber) ?? episodeNumber,
            'episodeTitle': title,
            'thumbnail': null,
            'hasDub': dubAvailable,
            'isFiller': isFiller,
            'metadata': "$dataMal-$episodeNumber",
          });
        }
      }
    }

    return episodes;
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    final serverListRes = await _getWithMirrors(
      "/ajax/server/list?servers=${Uri.encodeQueryComponent(episodeId)}",
      ajax: true,
    );

    final serverListJson = jsonDecode(serverListRes.body);
    final serverListHtml = serverListJson is Map ? serverListJson['result'] : null;

    if (serverListHtml is! String || serverListHtml.isEmpty) {
      update([], true);
      throw Exception("Failed to fetch server list. No HTML found.");
    }

    final serverListDoc = parse(serverListHtml);
    final groups = serverListDoc.querySelectorAll("div.servers div.type, div.servers");

    final servers = <Map<String, String?>>[];
    final seenLinkIds = <String>{};

    for (final group in groups) {
      final dataType = group.attributes['data-type']?.toLowerCase();
      final grpName = dataType ?? group.querySelector('label')?.text.trim() ?? group.firstChild?.text?.trim();
      final items = group.querySelector("ul")?.children;
      if (items == null) continue;

      final isDub = (grpName?.toLowerCase().contains("dub") ?? false);
      if (isDub != dub) continue;

      for (final item in items) {
        final serverName = item.text.trim();
        final linkId = item.attributes['data-link-id']?.trim();
        if (linkId == null || linkId.isEmpty || !seenLinkIds.add(linkId)) continue;
        servers.add({"srv_name": serverName, "link_id": linkId, "group_name": grpName});
      }
    }

    final seenStreamUrls = <String>{};
    final serverGetPath = "/ajax/server?get=";

    await Future.wait(servers.map((server) async {
      final linkId = server['link_id'];
      if (linkId == null || linkId.isEmpty) return;
      try {
        final serverRes = await _getWithMirrors(
          "$serverGetPath${Uri.encodeQueryComponent(linkId)}",
          ajax: true,
        );
        final serverJson = jsonDecode(serverRes.body);
        final srvResult = serverJson is Map ? serverJson['result'] : null;
        final streamUrl = srvResult is Map ? srvResult['url']?.toString().trim() : null;
        if (streamUrl == null || streamUrl.isEmpty) return;

        final extracted = await _extractStreams(streamUrl, server: server['srv_name']);
        final fresh = extracted.where((s) => seenStreamUrls.add(s.url)).toList();
        if (fresh.isNotEmpty) {
          update(fresh, false);
        }
      } catch (e) {
        Logs.app.log("<ANIKOTO> server ${server['srv_name']} failed: $e");
      }
    }));

    update([], true);
  }

  Future<List<VideoStream>> _extractStreams(String streamUrl, {String quality = "multi-quality", String? server}) async {
    final host = Uri.tryParse(streamUrl)?.host.toLowerCase() ?? '';

    if (host.contains("megaplay") || host.contains("vidtube") || streamUrl.contains('/stream/')) {
      return await VidtubeExtractor().extract(
        streamUrl,
        quality: quality,
        server: server,
        referer: '$_activeBase/',
      );
    }

    Logs.app.log("<ANIKOTO> Couldn't find extractor for $host ($streamUrl)");
    return [];
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    throw UnimplementedError();
  }
}
