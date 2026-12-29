import 'dart:convert';

import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/misc.dart';

class AnimeOnsen extends AnimeProvider {
  static String? _cachedToken;

  String get _activeToken {
    if (_cachedToken != null && _cachedToken!.isNotEmpty) return _cachedToken!;
    try {
      if (animeOnsenToken.isNotEmpty) {
        _cachedToken = animeOnsenToken;
        return animeOnsenToken;
      }
    } catch (_) {}
    return '';
  }

  Future<void> _ensureToken() async {
    if (_activeToken.isNotEmpty) return;
    try {
      await checkAndUpdateToken();
    } catch (_) {
      try {
        final token = await getToken();
        final value = token['token']?.toString() ?? '';
        if (value.isNotEmpty) {
          _cachedToken = value;
          animeOnsenToken = value;
        }
      } catch (_) {}
    }
  }

  Future<void> checkAndUpdateToken() async {
    final Map<dynamic, dynamic> currentToken = await getMiscVal("animeOnsenToken") ?? {};
    final currentTime = DateTime.now().millisecondsSinceEpoch / 1000;

    //get the new token if the old one is expired
    if ((currentToken.isNotEmpty && (currentToken['expiration'] < (currentTime + 3600))) || currentToken.isEmpty) {
      final token = await getToken();
      final modifiedMap = {
        'token': token['token'],
        'expiration': token['expiration'] + currentTime,
      };
      await storeMiscVal("animeOnsenToken", modifiedMap);
      _cachedToken = token['token']?.toString();
      animeOnsenToken = _cachedToken ?? '';
    } else {
      _cachedToken = currentToken['token']?.toString();
      animeOnsenToken = _cachedToken ?? '';
    }
  }

  Future<Map<String, dynamic>> getToken() async {
    const url = "https://auth.animeonsen.xyz/oauth/token";

    final body = {
      "client_id": "f296be26-28b5-4358-b5a1-6259575e23b7",
      "client_secret": "349038c4157d0480784753841217270c3c5b35f4281eaee029de21cb04084235",
      "grant_type": "client_credentials"
    };
    final res = await StreamResilience.post(
      url,
      body: body,
      timeout: const Duration(seconds: 12),
    );

    if (res.statusCode != 200) {
      throw Exception("Exception: couldnt generate AO token (${res.statusCode})");
    }

    final Map<String, dynamic> jsoned = jsonDecode(res.body);
    return {'expiration': jsoned['expires_in']!, 'token': jsoned['access_token']!};
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(String aliasId, {bool dub = false}) async {
    await _ensureToken();
    final baseUrl = 'https://api.animeonsen.xyz/v4/content/${aliasId}/episodes';
    final apiHeader = {
      "Authorization": "Bearer $_activeToken",
      "Accept": "application/json",
    };
    final res = await StreamResilience.get(
      baseUrl,
      headers: apiHeader,
      timeout: const Duration(seconds: 12),
    );
    if (res.statusCode != 200 || StreamResilience.isBlockedResponse(res.statusCode, res.body, url: baseUrl)) {
      return [];
    }
    final decoded = jsonDecode(res.body);
    if (decoded is! Map<String, dynamic>) return [];
    final Map<String, dynamic> jsoned = decoded;

    List<Map<String, dynamic>> episodes = [];

    int i = 1;
    for (final item in jsoned.keys) {
      final String? title = jsoned[item]["contentTitle_episode_en"];

      //we adding this as combination of alias and ep num
      episodes.add({
        'episodeLink': "$item+$aliasId",
        'episodeNumber': int.tryParse(item) ?? i,
        'episodeTitle': (title?.isEmpty ?? true) ? null : title,
      });
      i++;
    }

    return episodes;
  }

  @override
  Future<void> getStreams(String episodeId, Function(List<VideoStream> p1, bool p2) update,
      {bool dub = false, String? metadata}) async {
    final animeId = episodeId.split("+")[1];
    final episodeNumber = episodeId.split("+")[0];
    final baseUrl = "https://cdn.animeonsen.xyz/video/mp4-dash/${animeId}/${episodeNumber}/manifest.mpd";
    final subtitleUrl = "https://api.animeonsen.xyz/v4/subtitles/${animeId}/en-US/${episodeNumber}";
    final result = VideoStream(
        quality: "single",
        url: baseUrl,
        server: "animeonsen",
        backup: false,
        subtitle: subtitleUrl,
        customHeaders: { 'Referer': "https://www.animeonsen.xyz/" },
        subtitleFormat: SubtitleFormat.ASS.name);

    update([result], true);
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    await _ensureToken();
    query = query.replaceAll("-", "");
    final baseUrl = "https://api.animeonsen.xyz/v4/search/${Uri.encodeComponent(query)}";

    final headers = {
      "Authorization": "Bearer $_activeToken",
      "Accept": "application/json",
    };

    final res = await StreamResilience.get(
      baseUrl,
      headers: headers,
      timeout: const Duration(seconds: 12),
    );
    if (res.statusCode != 200 || StreamResilience.isBlockedResponse(res.statusCode, res.body, url: baseUrl)) {
      return [];
    }

    final List<Map<String, String?>> searchResults = [];
    final jsoned = jsonDecode(res.body);

    final results = jsoned is Map ? jsoned['result'] : null;
    if (results is! List) return searchResults;

    for (final item in results) {
      searchResults.add({
        'name': item['content_title_en'] ?? item['content_title'],
        'alias': item['content_id'],
        'imageUrl': "https://api.animeonsen.xyz/v4/image/210x300/${item['content_id']}",
      });
    }

    return searchResults;
  }

  @override
  Future<void> getDownloadSources(String episodeUrl, Function(List<VideoStream> p1, bool p2) update, {bool dub = false, String? metadata}) {
    throw UnimplementedError();
  }

  @override
  String get providerName => "animeonsen";
}
