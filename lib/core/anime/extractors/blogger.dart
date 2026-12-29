import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';

/// Extracts direct MP4 `googlevideo.com/videoplayback` streams from
/// `blogger.com/video.g?token=...` embeds used by Indonesian anime providers.
class BloggerExtractor {
  BloggerExtractor._();

  static final RegExp _videoPlaybackRegex = RegExp(
    r'''https://[^"'\s<>\\]+googlevideo\.com/videoplayback[^"'\s<>\\]+''',
    caseSensitive: false,
  );

  static String _qualityForItag(String url) {
    final m = RegExp(r'[?&]itag=(\d+)').firstMatch(url);
    final itag = int.tryParse(m?.group(1) ?? '');
    return switch (itag) {
      37 => '1080p',
      22 => '720p',
      59 => '480p',
      18 => '360p',
      _ => '720p',
    };
  }

  static Future<List<VideoStream>> extract(
    String embedUrl, {
    String serverLabel = 'Blogger',
    String? referer,
    bool backup = false,
  }) async {
    try {
      final res = await StreamResilience.get(
        embedUrl,
        headers: {
          'User-Agent': StreamResilience.defaultUserAgent,
          if (referer != null && referer.isNotEmpty) 'Referer': referer,
        },
        timeout: const Duration(seconds: 12),
        maxAttempts: 2,
        preferDoh: false,
      );
      if (res.statusCode < 200 || res.statusCode >= 300) return const [];

      final decoded = StreamResilience.unescapeUrl(res.body)
          .replaceAll(r'\u0026', '&')
          .replaceAll(r'\u003d', '=')
          .replaceAll(r'\u002f', '/')
          .replaceAll(r'\u003D', '=')
          .replaceAll(r'\u002F', '/')
          .replaceAll(r'\x26', '&')
          .replaceAll(r'\x3d', '=')
          .replaceAll('&quot;', '"')
          .replaceAll('&#34;', '"')
          .replaceAll('&amp;', '&');

      final seen = <String>{};
      final streams = <VideoStream>[];
      for (final m in _videoPlaybackRegex.allMatches(decoded)) {
        final url = m.group(0)!.trim();
        // Skip UMP-only chunks without itag or mime=video
        final hasItag = RegExp(r'[?&]itag=\d+').hasMatch(url);
        if (!hasItag) continue;
        if (!seen.add(url)) continue;

        final quality = _qualityForItag(url);
        streams.add(VideoStream(
          quality: quality,
          url: url,
          server: '$serverLabel ($quality)',
          backup: backup,
          customHeaders: const {
            'User-Agent': StreamResilience.defaultUserAgent,
            'Referer': 'https://www.blogger.com/',
          },
        ));
      }

      // Highest quality first (720p itag=22 before 360p itag=18)
      streams.sort((a, b) {
        final qa = int.tryParse(a.quality.replaceAll('p', '')) ?? 0;
        final qb = int.tryParse(b.quality.replaceAll('p', '')) ?? 0;
        return qb.compareTo(qa);
      });
      return streams;
    } catch (e) {
      Logs.app.log('<BLOGGER-EXT> failed for $embedUrl: $e');
      return const [];
    }
  }
}
