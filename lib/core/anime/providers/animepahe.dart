import 'dart:convert';
import 'dart:math';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/anime/extractors/kwik.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

class AnimePahe extends AnimeProvider {
  @override
  String providerName = "animepahe";

  static const List<String> _mirrors = [
    'https://animepahe.ru',
    'https://animepahe.su',
    'https://animepahe.pw',
  ];

  static String _activeBase = _mirrors.first;

  Map<String, String> _headersFor(String base) => {
        'Cookie': '__ddg1=;__ddg2_=',
        'Referer': '$base/',
        'Accept': 'application/json, text/html, */*',
      };

  Future<http.Response> _getWithMirrors(String path, {bool expectJson = false}) async {
    Object? lastError;
    final bases = path.startsWith('http')
        ? ['']
        : [_activeBase, ..._mirrors.where((m) => m != _activeBase)];
    for (final base in bases) {
      final url = path.startsWith('http') ? path : '$base$path';
      final effective = base.isEmpty ? _activeBase : base;
      try {
        final res = await StreamResilience.get(
          url,
          headers: _headersFor(effective),
          timeout: const Duration(seconds: 12),
        );
        if (res.statusCode != 200 || StreamResilience.isBlockedResponse(res.statusCode, res.body, url: url)) {
          lastError = Exception('AnimePahe blocked/HTTP ${res.statusCode}');
          continue;
        }
        if (expectJson && !res.body.trimLeft().startsWith('{')) {
          lastError = Exception('AnimePahe returned challenge HTML instead of JSON');
          continue;
        }
        if (base.isNotEmpty) _activeBase = base;
        return res;
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? Exception('AnimePahe unreachable');
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    query = query.replaceAll("-", "");
    final res = await _getWithMirrors(
      "/api?m=search&q=${Uri.encodeQueryComponent(query)}",
      expectJson: true,
    );
    final decoded = json.decode(res.body);
    final results = decoded is Map ? decoded['data'] : null;
    if (results is! List) return [];
    final List<Map<String, String?>> searchResults = [];
    for (final result in results.whereType<Map>()) {
      searchResults.add({
        'name': result['title']?.toString(),
        'alias': result['session']?.toString(),
        'imageUrl': result['poster']?.toString(),
      });
    }
    return searchResults;
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String session, {bool dub = false}) async {
    final List<dynamic> list = [];
    final String path = "/api?m=release&id=${Uri.encodeQueryComponent(session)}&sort=episode_asc";
    final data = await _getWithMirrors(path, expectJson: true);
    final bodyDecoded = json.decode(data.body);
    if (bodyDecoded is! Map || bodyDecoded['data'] is! List) return [];

    list.addAll(bodyDecoded['data'] as List);
    final int totalPages = (bodyDecoded['last_page'] as num?)?.toInt() ?? 1;

    for (int i = 1; i < totalPages; i++) {
      if (i > 6) break;
      final res = await _getWithMirrors("$path&page=${i + 1}", expectJson: true);
      final pageDecoded = json.decode(res.body);
      if (pageDecoded is Map && pageDecoded['data'] is List) {
        list.addAll(pageDecoded['data'] as List);
      }
    }

    final List<Map<String, dynamic>> episodeLinks = [];

    for (int i = 0; i < list.length; i++) {
      final item = list[i];
      if (item is! Map) continue;
      final episodeLink = "$_activeBase/play/$session/${item['session']}";
      final String? thumbnail = item['snapshot']?.toString();
      final filler = item['filler'] != 0;
      final rawTitle = item['title']?.toString();
      final String? title = (rawTitle == null || rawTitle.isEmpty) ? null : rawTitle;
      final bool hasDub = item['audio'] != 'jpn';
      final epNum = (item['episode'] is num) ? (item['episode'] as num).toInt() : (i + 1);
      episodeLinks.add({
        'episodeLink': episodeLink,
        'episodeNumber': epNum,
        'thumbnail': thumbnail,
        'episodeTitle': title,
        'isFiller': filler,
        'hasDub': hasDub,
      });
    }

    return episodeLinks;
  }

  @override
  Future<void> getStreams(String episodeUrl, Function(List<VideoStream> list, bool) update,
      {bool dub = false, String? metadata}) async {
    final data = await _getWithMirrors(episodeUrl, expectJson: false);
    final document = html.parse(data.body);
    final streams = document.querySelectorAll('div#resolutionMenu > button');
    final links = <Map<String, String>>[];
    for (final e in streams) {
      final link = e.attributes['data-src'] ?? '';
      if (link.isEmpty) continue;
      final parts = e.text.split('·');
      if (parts.length < 2) continue;
      final server = parts[0].trim();
      final quality = parts[1].trim();
      final hasDub = quality.toLowerCase().split(' ').contains("eng");
      if (dub == hasDub) {
        links.add({'link': link, 'server': server, 'quality': quality});
      }
    }

    if (links.isEmpty) {
      update([], true);
      return;
    }

    await Future.wait(links.map((e) async {
      try {
        final res = await Kwik().extract(e['link']!, server: e['server'], quality: e['quality']);
        if (res.isNotEmpty) update(res, false);
      } catch (_) {}
    }));
    update([], true);
  }

  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream> list, bool) update,
      {bool dub = false, String? metadata}) async {
        throw UnimplementedError("Direct Download Extractor is Broken");
    // final data = await http.get(Uri.parse(episodeUrl), headers: _headers);
    // final document = html.parse(data.body);
    // final downloadQualities = document.querySelectorAll('div#pickDownload > a');
    // final List<Map<String, String>> links = [];
    // downloadQualities.forEach((e) {
    //   final link = e.attributes['href'] ?? '';
    //   final text = e.text;
    //   final quality = text.split('·')[1].trim().replaceAll(RegExp(r'\(\d+MB\)'), "");
    //   final server = text.split('·')[0].trim();
    //   final size = RegExp(r'(\d+MB)').firstMatch(text);
    //   links.add({'link': link, 'quality': quality, 'server': server, 'size': size?.group(1) ?? '?? MB'});
    // });

    // final totalStreams = links.length;
    // int returns = 0;

    // for (final e in links) {
    //   final isDub = e['quality']?.toLowerCase().contains('eng') ?? false;
    //   if (isDub != dub) {
    //     returns++;
    //     if (returns == totalStreams) update([], totalStreams == returns);
    //     continue;
    //   }
    //   final downloadLink = _extractDownloadLink(e['link'] ?? '');
    //   downloadLink.then((val) {
    //     returns++;
    //     update([
    //       VideoStream(
    //         quality: (e['quality'] ?? "unknown-quality") + " [${e['size']}]",
    //         server: e['server'] ?? "unknown",
    //         url: val.$1,
    //         customHeaders: {
    //           'Referer': val.$2,
    //         },
    //         backup: false,
    //         subtitle: null,
    //         subtitleFormat: null,
    //       ),
    //     ], returns == totalStreams);
    //   }).catchError((error) {
    //     print(error);
    //     returns++;
    //     update([], returns == totalStreams);
    //   });
    // }
  }

  final _map = "0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ+/";

  int _getString(List<String> content, int s1) {
    final s2 = 10;
    final slice = _map.substring(0, s2);
    int acc = 0;
    content.reversed.toList().asMap().forEach((index, c) {
      acc += (RegExp(r'\d').hasMatch(c) ? int.parse(c) : 0) * pow(s1, index).toInt();
    });
    String k = "";
    while (acc > 0) {
      k = slice[acc % s2] + k;
      acc = (acc / s2).floor();
    }
    return int.parse(k);
  }

  String _decrypt(String fullKey, String key, int v1, int v2) {
    String r = "";
    int i = 0;
    while (i < fullKey.length) {
      String s = "";
      while (fullKey[i] != key[v2]) {
        s += fullKey[i];
        i++;
      }
      for (int j = 0; j < key.length; j++) {
        s = s.replaceAll(RegExp(key[j]), j.toString());
      }
      r += String.fromCharCode(_getString(s.split(""), v2) - v1);
      i++;
    }
    return r;
  }

  // ignore: unused_element
  Future<(String, String)> _extractDownloadLink(String downloadLink) async {
    if (downloadLink == '') throw new Exception("Invalid download link");
    final redirectRegex = RegExp(r'\("href","(.*?)"\)');
    final paramRegex = RegExp(r'\("(\w+)",\d+,"(\w+)",(\d+),(\d+),(\d+)\)');
    final urlRegex = RegExp(r'action="(.+?)"');
    final tokenRegex = RegExp(r'value="(.+?)"');

    final resp = await http.get(Uri.parse(downloadLink), headers: {'referer': downloadLink});
    final scripts = html.parse(resp.body).querySelectorAll('script');
    String? kwikLink;
    scripts.forEach((e) {
      if (kwikLink != null) return;
      if (e != '') {
        final match = redirectRegex.allMatches(e.innerHtml);
        if (match.isNotEmpty) {
          kwikLink = match.toList()[1].group(1);
        }
      }
    });
    if (kwikLink == null) throw new Exception("Couldnt extract kwik link");

    final kwikRes = await http.get(Uri.parse(kwikLink ?? ""));
    final cookies = kwikRes.headers['set-cookie'];
    final match = paramRegex.firstMatch(kwikRes.body);
    if (match == null) throw new Exception("Couldnt extract download link");
    final fullKey = match.group(1)!;
    final key = match.group(2)!;
    final v1 = int.parse(match.group(3)!);
    final v2 = int.parse(match.group(4)!);

    final decrypted = _decrypt(fullKey, key, v1, v2);
    final postUrl = urlRegex.firstMatch(decrypted)!.group(1);
    final token = tokenRegex.firstMatch(decrypted)!.group(1);

    try {
      final r2 = await http.post(
        Uri.parse(postUrl!),
        body: {'_token': token},
        headers: {'referer': kwikLink!, 'cookie': cookies!},
      );
      final mp4Url = r2.headers['location'];
      if (mp4Url == null) throw new Exception("Couldnt extract media link");
      return (mp4Url, kwikLink!);
    } catch (err) {
      print(err);
      rethrow;
    }
  }
}
