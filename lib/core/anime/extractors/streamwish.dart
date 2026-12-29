import 'package:html/parser.dart' as html;
import 'package:js_unpack/js_unpack.dart';
import 'package:kumaanime/core/anime/extractors/type.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

class StreamWish extends AnimeExtractor {
  Future<List<VideoStream>> extract(
    String streamUrl, {
    String? label,
    Map<String, String>? headersOverrides,
  }) async {
    if (streamUrl.isEmpty) {
      throw Exception("ERROR: INVALID STREAM LINK");
    }

    final serverName = label ?? "streamwish";
    final pageUri = Uri.parse(streamUrl);
    final resp = await StreamResilience.get(
      streamUrl,
      headers: headersOverrides ?? {'Referer': 'https://${pageUri.host}/'},
      timeout: const Duration(seconds: 15),
    );
    final res = resp.body;
    final doc = html.parse(res);
    String streamLink = '';
    String? subtitles;
    String unpackedData = "";

    for (final element in doc.querySelectorAll('script')) {
      if (streamLink.isNotEmpty) break;
      final scriptBody = element.innerHtml;
      try {
        final packed = RegExp(r'eval\(function\(p,a,c,k,e,[dr]\)').firstMatch(scriptBody);
        if (packed != null) {
          final String data = JsUnpack(scriptBody).unpack();
          unpackedData = data;
          final dataMatch = RegExp(r'sources\s*:\s*\[([\s\S]*?)\]').firstMatch(data)?.group(1) ?? '';
          final directFile = RegExp(r'''file\s*:\s*["']([^"']+)["']''').firstMatch(dataMatch)?.group(1);
          streamLink = directFile ?? dataMatch.replaceAll(RegExp(r'[{}"\s]|file:'), '');
        } else {
          final direct = RegExp(r'''file\s*:\s*["'](https?://[^"']+)["']''').firstMatch(scriptBody);
          if (direct != null) {
            unpackedData = scriptBody;
            streamLink = direct.group(1) ?? '';
          }
        }
      } catch (_) {}

      if (unpackedData.isNotEmpty) {
        final subtitleData = RegExp(r'tracks\s*:\s*\[([\s\S]*?)\]').firstMatch(unpackedData);
        if (subtitleData != null) {
          subtitles ??= _extractEnglishSubtitleLink(subtitleData.group(1) ?? "");
        }
        final uri = Uri.tryParse(streamLink);
        if (uri == null || !uri.hasScheme) {
          final extracted = _extractLinksObject(unpackedData);
          for (final variable in streamLink.split("||")) {
            final cleaned = variable.trim().replaceAll(RegExp(r'^links\.'), '');
            final resolved = extracted[cleaned];
            if (resolved != null && resolved.startsWith('http')) {
              streamLink = resolved;
              break;
            }
          }
          if (streamLink.isEmpty || !(Uri.tryParse(streamLink)?.hasScheme ?? false)) {
            streamLink = extracted.values.firstWhere(
              (v) => v.startsWith('http') && (v.contains('.m3u8') || v.contains('.mp4')),
              orElse: () => '',
            );
          }
        }
      }
    }

    streamLink = StreamResilience.unescapeUrl(streamLink);
    if (streamLink.startsWith('/')) {
      streamLink = pageUri.resolve(streamLink).toString();
    }
    if (streamLink.isEmpty || !StreamResilience.isLikelyPlayableUrl(streamLink)) {
      throw Exception("Couldnt get any $serverName streams");
    }

    return [
      VideoStream(
        server: serverName,
        url: streamLink,
        quality: "multi-quality",
        backup: false,
        subtitle: subtitles != null ? StreamResilience.unescapeUrl(subtitles) : null,
        subtitleFormat: subtitles != null
            ? (subtitles.toLowerCase().endsWith(".vtt")
                ? "vtt"
                : subtitles.toLowerCase().endsWith(".srt")
                    ? "srt"
                    : "ass")
            : null,
        customHeaders: headersOverrides ??
            {
              "User-Agent": StreamResilience.defaultUserAgent,
              "Referer": streamUrl,
              "Origin": "https://${pageUri.host}",
            },
      )
    ];
  }

  String? _extractEnglishSubtitleLink(String input) {
    final regex = RegExp(r'\{[^}]*file\s*:\s*"([^"]+)"[^}]*label\s*:\s*"English"[^}]*kind\s*:\s*"captions"',
        caseSensitive: false, multiLine: true);
    final match = regex.firstMatch(input);
    return match != null ? match.group(1) : null;
  }

  Map<String, String> _extractLinksObject(String input) {
    final regex = RegExp(r'var\s+links\s*=\s*\{([\s\S]*?)\};');
    final match = regex.firstMatch(input);

    if (match == null) return {};

    final objectBody = match.group(1)!;
    final entries = RegExp(r'"?(\w+)"?\s*:\s*"((?:\\.|[^"\\])*)"')
        .allMatches(objectBody)
        .map((m) => MapEntry(m.group(1)!, m.group(2)!));

    return Map.fromEntries(entries);
  }
}
