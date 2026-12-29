import 'dart:convert';

import 'package:kumaanime/core/anime/extractors/type.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

class DesuStream extends AnimeExtractor {
  @override
  Future<List<VideoStream>> extract(String streamUrl, {String? label, String? quality}) async {
    if (streamUrl.isEmpty) {
      throw Exception("ERROR: INVALID STREAM LINK");
    }

    final serverName = label ?? "desustream";
    final host = Uri.parse(streamUrl).host;
    final body = await _fetch(streamUrl, referer: "https://$host/");

    final bloggerUrl = RegExp(r'''https://www\.blogger\.com/video\.g\?token=[^"' <]+''')
        .firstMatch(body)
        ?.group(0);
    if (bloggerUrl != null) {
      final bloggerStreams = await _extractBlogger(
        StreamResilience.unescapeUrl(bloggerUrl),
        serverName,
      );
      if (bloggerStreams.isNotEmpty) return bloggerStreams;
    }

    final direct = _findDirectLink(body);
    if (direct != null) {
      final isGoogleVideo = direct.contains('googlevideo.com');
      return [
        VideoStream(
          server: serverName,
          url: direct,
          quality: (quality != null && quality.isNotEmpty && quality != 'unknown')
              ? quality
              : "multi-quality",
          backup: false,
          customHeaders: {
            "User-Agent": StreamResilience.defaultUserAgent,
            "Referer": isGoogleVideo ? "https://www.blogger.com/" : streamUrl,
          },
        ),
      ];
    }

    throw Exception("Couldnt get any $serverName streams");
  }

  Future<List<VideoStream>> _extractBlogger(String bloggerUrl, String serverName) async {
    final body = await _fetch(bloggerUrl, referer: "https://www.blogger.com/");
    final config = RegExp(r'VIDEO_CONFIG\s*=\s*(\{.*?\})\s*<').firstMatch(body)?.group(1) ??
        RegExp(r'"streams":\s*(\[.*?\])').firstMatch(body)?.group(0);
    if (config == null) return [];

    final normalized = config.startsWith('"streams"') ? '{$config}' : config;
    try {
      final decoded = json.decode(normalized) as Map<String, dynamic>;
      final streams = (decoded['streams'] as List?) ?? [];
      final result = <VideoStream>[];
      for (final stream in streams) {
        final rawUrl = stream['play_url']?.toString();
        if (rawUrl == null || rawUrl.isEmpty) continue;
        final url = StreamResilience.unescapeUrl(rawUrl);
        result.add(VideoStream(
          server: serverName,
          url: url,
          quality: _formatToQuality(stream['format_id']),
          backup: false,
          customHeaders: const {
            "User-Agent": StreamResilience.defaultUserAgent,
            "Referer": "https://www.blogger.com/",
          },
        ));
      }
      return result;
    } catch (_) {
      return [];
    }
  }

  String _formatToQuality(dynamic formatId) {
    switch (formatId?.toString()) {
      case '18':
        return '360p';
      case '22':
        return '720p';
      case '37':
        return '1080p';
      default:
        return 'default';
    }
  }

  String? _findDirectLink(String body) {
    final patterns = [
      RegExp(r'''<source[^>]+src=["'](https?://[^"']+)["']''', caseSensitive: false),
      RegExp(r'''file\s*:\s*['"](https?://[^'"]+)['"]'''),
      RegExp(r'''sources\s*:\s*\[\s*\{[^}]*['"]?(https?://[^'"]+\.(?:m3u8|mp4)[^'"]*)['"]?'''),
      RegExp(r'''src\s*:\s*['"](https?://[^'"]+\.(?:m3u8|mp4)[^'"]*)['"]'''),
      RegExp(r'''https?://[^\s"'<>]+googlevideo\.com/videoplayback[^\s"'<>]+'''),
      RegExp(r'''https?://[^\s"'<>]+\.(?:m3u8|mp4)(?:\?[^\s"'<>]*)?''', caseSensitive: false),
    ];
    for (final pattern in patterns) {
      final match = pattern.firstMatch(body);
      if (match != null) {
        final raw = match.groupCount >= 1 ? match.group(1)! : match.group(0)!;
        final clean = StreamResilience.unescapeUrl(raw);
        if (StreamResilience.isLikelyPlayableUrl(clean)) return clean;
      }
    }
    return null;
  }

  Future<String> _fetch(String url, {required String referer}) async {
    final res = await StreamResilience.get(
      url,
      headers: {'Referer': referer},
      timeout: const Duration(seconds: 18),
      preferDoh: false,
    );
    return res.body;
  }
}
