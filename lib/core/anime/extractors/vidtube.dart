import 'dart:convert';
import 'dart:typed_data';

import 'package:encrypt/encrypt.dart' as enc;
import 'package:html/parser.dart';
import 'package:kumaanime/core/anime/extractors/type.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

class VidtubeExtractor implements AnimeExtractor {
  static String _cachedEncKey = 'i?LMTAx0Q6,:}50U';
  static String _cachedEncIv = "W0;27ToaUpl_P%'c";

  Uint8List _padBytes(String value, int length) {
    final encoded = utf8.encode(value);
    final out = Uint8List(length);
    final count = encoded.length < length ? encoded.length : length;
    out.setRange(0, count, encoded);
    return out;
  }

  Uint8List _decodeBase64Url(String input) {
    final normalized = base64Url.normalize(input.trim());
    return base64Url.decode(normalized);
  }

  Map<String, dynamic>? _decryptEncPayload(
    String encrypted, {
    String? keyOverride,
    String? ivOverride,
  }) {
    try {
      final cipherBytes = _decodeBase64Url(encrypted);
      final key = enc.Key(_padBytes(keyOverride ?? _cachedEncKey, 32));
      final iv = enc.IV(_padBytes(ivOverride ?? _cachedEncIv, 16));
      final decrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
      final plain = decrypter.decrypt(enc.Encrypted(cipherBytes), iv: iv);
      final decoded = jsonDecode(plain);
      if (decoded is Map<String, dynamic>) return decoded;
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<(String, String)?> _refreshKeysFromPlayerJs(String htmlBody, String origin) async {
    final scriptMatch = RegExp(
      r'''src=["']([^"']*e1-player[^"']*\.js[^"']*)["']''',
      caseSensitive: false,
    ).firstMatch(htmlBody);
    if (scriptMatch == null) return null;
    final rawSrc = scriptMatch.group(1)!;
    final jsUrl = rawSrc.startsWith('http')
        ? rawSrc
        : (rawSrc.startsWith('//') ? 'https:$rawSrc' : '$origin/${rawSrc.replaceFirst(RegExp(r'^/+'), '')}');
    try {
      final res = await StreamResilience.get(
        jsUrl,
        headers: {'Referer': '$origin/'},
        timeout: const Duration(seconds: 10),
        maxAttempts: 1,
      );
      if (res.statusCode != 200) return null;
      final key = RegExp(r'''SOURCE_ENC_KEY\s*=\s*["']([^"']+)["']''').firstMatch(res.body)?.group(1);
      final iv = RegExp(r'''SOURCE_ENC_IV\s*=\s*["']([^"']+)["']''').firstMatch(res.body)?.group(1);
      if (key != null && iv != null) {
        _cachedEncKey = key;
        _cachedEncIv = iv;
        return (key, iv);
      }
    } catch (_) {}
    return null;
  }

  String? _pickSubtitle(dynamic rawTracks) {
    if (rawTracks is! List) return null;
    final subs = rawTracks
        .whereType<Map>()
        .where((t) => (t['kind']?.toString().toLowerCase() ?? '') == 'captions')
        .toList();
    if (subs.isEmpty) return null;

    String? pickByMatcher(bool Function(Map) test) {
      for (final s in subs) {
        if (test(s)) {
          final file = s['file']?.toString().trim();
          if (file != null && file.isNotEmpty) return StreamResilience.unescapeUrl(file);
        }
      }
      return null;
    }

    return pickByMatcher((s) {
          final l = (s['label'] ?? s['lang'] ?? '').toString().toLowerCase();
          return l.contains('indones');
        }) ??
        pickByMatcher((s) {
          final l = (s['label'] ?? s['lang'] ?? '').toString().toLowerCase();
          return l.contains('english') || l == 'en' || l == 'eng';
        }) ??
        pickByMatcher((s) => s['default'] == true) ??
        pickByMatcher((_) => true);
  }

  String? _subtitleFormatOf(String? url) {
    if (url == null || url.isEmpty) return null;
    final low = url.toLowerCase();
    if (low.contains('.ass') || low.contains('.ssa')) return 'ass';
    if (low.contains('.srt')) return 'srt';
    return 'vtt';
  }

  @override
  Future<List<VideoStream>> extract(
    String streamUrl, {
    String quality = "multi-quality",
    String? server,
    String? referer,
  }) async {
    final uri = Uri.parse(streamUrl);
    final origin = '${uri.scheme}://${uri.host}';
    final streamSite = await StreamResilience.get(
      streamUrl,
      headers: {
        if (referer != null && referer.isNotEmpty) 'Referer': referer,
      },
      timeout: const Duration(seconds: 15),
      preferDoh: false,
    );
    if (streamSite.statusCode != 200) {
      throw Exception('Embed page returned HTTP ${streamSite.statusCode}');
    }

    final doc = parse(streamSite.body);
    final playerEl = doc.getElementById('megaplay-player') ??
        doc.querySelector('[data-id][id*="player"]');
    final id = playerEl?.attributes['data-id']?.trim();

    if (id == null || id.isEmpty) {
      throw Exception("Failed to extract video ID from the video page.");
    }

    final nonEmptySegments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final type = nonEmptySegments.isNotEmpty ? nonEmptySegments.last : 'sub';
    final serverParam = uri.queryParameters['s'];
    final querySuffix = (serverParam != null && serverParam.isNotEmpty)
        ? '&s=${Uri.encodeQueryComponent(serverParam)}'
        : '';

    final ajaxHeaders = {
      'X-Requested-With': 'XMLHttpRequest',
      'Referer': streamUrl,
      'Origin': origin,
      'Accept': 'application/json, text/javascript, */*; q=0.01',
    };

    Map<String, dynamic>? jsonResponse;
    for (final endpoint in ['getSourcesNew', 'getSources']) {
      final apiUrl = '$origin/stream/$endpoint?id=${Uri.encodeQueryComponent(id)}&type=${Uri.encodeQueryComponent(type)}$querySuffix';
      try {
        final resp = await StreamResilience.get(
          apiUrl,
          headers: ajaxHeaders,
          timeout: const Duration(seconds: 15),
          preferDoh: false,
        );
        if (resp.statusCode == 200) {
          final parsed = jsonDecode(resp.body);
          if (parsed is Map) {
            jsonResponse = Map<String, dynamic>.from(parsed);
            if (jsonResponse['sources'] != null || jsonResponse['enc'] != null) {
              break;
            }
          }
        }
      } catch (_) {}
    }

    if (jsonResponse == null) {
      throw Exception('Failed to fetch stream sources from $origin');
    }

    String? playlist;
    final sources = jsonResponse['sources'];
    if (sources is Map) {
      playlist = sources['file']?.toString().trim();
    } else if (sources is List && sources.isNotEmpty && sources.first is Map) {
      playlist = (sources.first as Map)['file']?.toString().trim();
    }

    if (playlist == null || playlist.isEmpty) {
      final encPayload = jsonResponse['enc']?.toString().trim();
      if (encPayload != null && encPayload.isNotEmpty) {
        var decrypted = _decryptEncPayload(encPayload);
        if (decrypted == null) {
          final freshKeys = await _refreshKeysFromPlayerJs(streamSite.body, origin);
          if (freshKeys != null) {
            decrypted = _decryptEncPayload(
              encPayload,
              keyOverride: freshKeys.$1,
              ivOverride: freshKeys.$2,
            );
          }
        }
        playlist = decrypted?['file']?.toString().trim();
      }
    }

    if (playlist == null || playlist.isEmpty) {
      throw Exception("No video sources found.");
    }

    playlist = StreamResilience.unescapeUrl(playlist);
    final sub = _pickSubtitle(jsonResponse['tracks']);

    final videoStream = VideoStream(
      quality: quality,
      url: playlist,
      server: server ?? uri.host.split('.').first,
      backup: false,
      subtitle: sub,
      subtitleFormat: _subtitleFormatOf(sub),
      customHeaders: {
        'User-Agent': StreamResilience.defaultUserAgent,
        'Referer': '$origin/',
        'Origin': origin,
      },
    );

    return [videoStream];
  }
}
