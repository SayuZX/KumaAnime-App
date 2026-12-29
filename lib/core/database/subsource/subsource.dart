import 'dart:async';
import 'dart:convert';

import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/subsource/subsourceTypes.dart';

class SubSourceApi {
  static const baseUrl = "https://api.subsource.net/v1";

  static const _timeout = Duration(seconds: 15);

  static const Map<String, String> _headers = {
    'User-Agent': StreamResilience.defaultUserAgent,
    'Accept': 'application/json',
    'Content-Type': 'application/json',
  };

  Future<List<SubSourceSearchResult>> searchMedia(String query) async {
    final url = "$baseUrl/movie/search";
    Logs.subtitle.log("[SUBSOURCE] search query='$query' url=$url");
    try {
      final res = await StreamResilience.post(
        url,
        headers: _headers,
        body: jsonEncode({
          'query': query,
          'includeSeasons': true,
          'limit': 15,
        }),
        timeout: _timeout,
        maxAttempts: 2,
        preferDoh: false,
      );
      Logs.subtitle.log("[SUBSOURCE] search status=${res.statusCode}");
      if (res.statusCode < 200 || res.statusCode > 299) return [];

      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final results = json is Map ? json['results'] : null;
      if (results is! List) return [];

      final parsed = results
          .whereType<Map>()
          .map((e) => SubSourceSearchResult.fromMap(
              Map<String, dynamic>.from(e)))
          .where((r) => r.link.isNotEmpty)
          .toList();
      Logs.subtitle.log(
          "[SUBSOURCE] search found ${parsed.length} results: ${parsed.map((r) => r.title).take(5).join(' | ')}");
      return parsed;
    } catch (err) {
      Logs.subtitle.log("[SUBSOURCE] search failed: $err");
      return [];
    }
  }

  Future<List<SubSourceSubtitle>> getSubtitlesForResult(
      SubSourceSearchResult result) async {
    final rawLink = result.link.trim();
    final path = rawLink.startsWith('/subtitles/')
        ? rawLink
        : rawLink.replaceFirst(RegExp(r'^/(series|movie)/'), '/subtitles/');
    final url = "$baseUrl${path.startsWith('/') ? path : '/$path'}";
    Logs.subtitle.log("[SUBSOURCE] fetch subtitles url=$url");
    try {
      final res = await StreamResilience.get(
        url,
        headers: _headers,
        timeout: _timeout,
        maxAttempts: 2,
        preferDoh: false,
      );
      Logs.subtitle.log("[SUBSOURCE] subtitles status=${res.statusCode}");
      if (res.statusCode < 200 || res.statusCode > 299) return [];

      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final subs = json is Map ? json['subtitles'] : null;
      if (subs is! List) return [];

      final parsed = subs
          .whereType<Map>()
          .map((e) =>
              SubSourceSubtitle.fromMap(Map<String, dynamic>.from(e)))
          .where((s) => s.link.isNotEmpty)
          .toList();
      Logs.subtitle.log("[SUBSOURCE] parsed ${parsed.length} subtitles");
      return parsed;
    } catch (err) {
      Logs.subtitle.log("[SUBSOURCE] subtitles fetch failed: $err");
      return [];
    }
  }

  Future<String?> getDownloadUrl(String subtitleLink) async {
    final url = "$baseUrl/subtitle/$subtitleLink";
    Logs.subtitle.log("[SUBSOURCE] resolve download url=$url");
    try {
      final res = await StreamResilience.get(
        url,
        headers: _headers,
        timeout: _timeout,
        maxAttempts: 2,
        preferDoh: false,
      );
      Logs.subtitle.log("[SUBSOURCE] resolve status=${res.statusCode}");
      if (res.statusCode < 200 || res.statusCode > 299) return null;

      final json = jsonDecode(utf8.decode(res.bodyBytes));
      final subtitle = json is Map ? json['subtitle'] : null;
      final token = subtitle is Map ? subtitle['download_token'] : null;
      if (token == null || token.toString().isEmpty) return null;

      final downloadUrl = "$baseUrl/subtitle/download/$token";
      Logs.subtitle.log("[SUBSOURCE] download url=$downloadUrl");
      return downloadUrl;
    } catch (err) {
      Logs.subtitle.log("[SUBSOURCE] resolve download failed: $err");
      return null;
    }
  }
}
