import 'dart:convert';

import 'package:html/parser.dart' as html;
import 'package:kumaanime/core/anime/extractors/type.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

/// Extractor for `filedon.co/embed/<slug>` Inertia pages used by OtakuDesu.
class FiledonExtractor extends AnimeExtractor {
  @override
  Future<List<VideoStream>> extract(
    String streamUrl, {
    String? label,
    String? quality,
  }) async {
    if (streamUrl.isEmpty) {
      throw Exception('ERROR: INVALID FILEDON LINK');
    }

    final res = await StreamResilience.get(
      streamUrl,
      headers: const {'Referer': 'https://otakudesu.show/'},
      timeout: const Duration(seconds: 15),
      preferDoh: false,
    );
    if (res.statusCode != 200) {
      throw Exception('Filedon returned HTTP ${res.statusCode}');
    }

    final doc = html.parse(res.body);
    final dataPage = doc.querySelector('#app[data-page]')?.attributes['data-page'] ??
        doc.querySelector('[data-page]')?.attributes['data-page'];

    String? mediaUrl;
    int? sizeBytes;

    if (dataPage != null && dataPage.isNotEmpty) {
      try {
        final decoded = jsonDecode(dataPage);
        if (decoded is Map) {
          final props = decoded['props'];
          if (props is Map) {
            final media = props['media'];
            if (media is Map) {
              final hls = media['hls_url']?.toString().trim();
              if (hls != null && hls.startsWith('http')) {
                mediaUrl = hls;
              }
            }
            final direct = props['url']?.toString().trim();
            if ((mediaUrl == null || mediaUrl.isEmpty) &&
                direct != null &&
                direct.startsWith('http')) {
              mediaUrl = direct;
            }
            final files = props['files'];
            if (files is Map && files['size'] is num) {
              sizeBytes = (files['size'] as num).toInt();
            }
          }
        }
      } catch (_) {}
    }

    mediaUrl ??= RegExp(
      r'''https://[^"'\s<>]+\.r2\.cloudflarestorage\.com/[^"'\s<>]+''',
      caseSensitive: false,
    ).firstMatch(res.body)?.group(0);

    if (mediaUrl == null || mediaUrl.isEmpty) {
      throw Exception('Could not extract Filedon media URL');
    }

    final cleanUrl = StreamResilience.unescapeUrl(mediaUrl);
    final baseQuality = (quality != null && quality.isNotEmpty && quality != 'unknown')
        ? quality
        : (RegExp(r'(2160|1440|1080|720|480|360)p', caseSensitive: false)
                .firstMatch(cleanUrl)
                ?.group(0) ??
            'HD');
    final sizeLabel = sizeBytes != null && sizeBytes > 0
        ? ' [${(sizeBytes / (1024 * 1024)).round()} MB]'
        : '';

    return [
      VideoStream(
        server: label ?? 'Filedon',
        url: cleanUrl,
        quality: '$baseQuality$sizeLabel',
        backup: false,
        customHeaders: const {
          'User-Agent': StreamResilience.defaultUserAgent,
          'Referer': 'https://filedon.co/',
        },
      ),
    ];
  }
}
