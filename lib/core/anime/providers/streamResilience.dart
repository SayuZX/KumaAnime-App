import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:kumaanime/core/anime/providers/dohHttpClient.dart';
import 'package:kumaanime/core/anime/providers/nativeHttpClient.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/app/logging.dart';

/// Shared retry, DoH fallback, HTML entity decoding, and stream URL validation
/// helpers used across anime/movie providers and extractors.
class StreamResilience {
  StreamResilience._();

  static const String defaultUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0 Safari/537.36';

  static final RegExp _embedPagePattern = RegExp(
    r'(/iframe|videonode\.de|youtube\.com|youtu\.be|^https?://[^/]+/e/[A-Za-z0-9_-]+/?$)',
    caseSensitive: false,
  );

  static final RegExp _mediaExtensionPattern = RegExp(
    r'\.(m3u8|m3u|mp4|mkv|webm|mpd|ts|txt)(\?|$)',
    caseSensitive: false,
  );

  static final RegExp _knownMediaPathPattern = RegExp(
    r'(/videoplayback\b|/hls\d*/|/playlist/|/play/|manifest\.mpd|/master\b)',
    caseSensitive: false,
  );

  /// Unescapes common HTML and JSON escape sequences found in scraped URLs.
  static String unescapeUrl(String raw) {
    return raw
        .trim()
        .replaceAll('&amp;', '&')
        .replaceAll('&#038;', '&')
        .replaceAll('&#38;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#x2F;', '/')
        .replaceAll(r'\/', '/');
  }

  /// Returns true when [body] or [url] indicates an Indonesian ISP block page
  /// (TrustPositif / Internet Positif) or Cloudflare WAF challenge.
  static bool isBlockedResponse(int statusCode, String body, {String url = ''}) {
    final lowUrl = url.toLowerCase();
    if (lowUrl.contains('internet-positif') ||
        lowUrl.contains('internetpositif') ||
        lowUrl.contains('trustpositif')) {
      return true;
    }
    if (body.contains('internet-positif.info') || body.contains('TRUST+ Positif')) {
      return true;
    }
    if (statusCode == 429) return true;
    if (statusCode == 403 || statusCode == 503) {
      if (body.contains('<title>Just a moment') ||
          body.contains('Attention Required! | Cloudflare') ||
          body.contains('cf-browser-verification') ||
          body.contains('ddos-guard')) {
        return true;
      }
    }
    return false;
  }

  static bool _isRetryableError(Object err) {
    return err is TimeoutException ||
        err is SocketException ||
        err is HandshakeException ||
        err is http.ClientException ||
        err is HttpException;
  }

  /// Performs an HTTP GET with automatic retry and DoH fallback.
  ///
  /// When [preferDoh] is true (default), requests go through [DohHttpClient]
  /// first to bypass ISP DNS hijacking, with automatic retry and fallback to
  /// [NativeHttpClient] on transient socket/TLS resets.
  static Future<http.Response> get(
    String url, {
    Map<String, String>? headers,
    Duration timeout = const Duration(seconds: 15),
    int maxAttempts = 2,
    bool preferDoh = true,
  }) async {
    final uri = Uri.parse(url);
    final mergedHeaders = <String, String>{
      'User-Agent': defaultUserAgent,
      ...?headers,
    };

    Object? lastError;
    http.Response? lastResponse;
    final clients = preferDoh
        ? <http.Client>[DohHttpClient.instance, NativeHttpClient.instance]
        : <http.Client>[NativeHttpClient.instance, DohHttpClient.instance];

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
      }
      final client = clients[attempt % clients.length];
      try {
        final res = await client.get(uri, headers: mergedHeaders).timeout(timeout);
        lastResponse = res;
        if (res.statusCode >= 500 && attempt + 1 < maxAttempts) {
          continue;
        }
        if (isBlockedResponse(res.statusCode, res.body, url: url) &&
            attempt + 1 < maxAttempts) {
          continue;
        }
        return res;
      } catch (e) {
        lastError = e;
        if (!_isRetryableError(e) && attempt + 1 >= maxAttempts) rethrow;
      }
    }

    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('Request failed for $url');
  }

  /// Performs an HTTP POST with automatic retry and DoH fallback.
  static Future<http.Response> post(
    String url, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 15),
    int maxAttempts = 2,
    bool preferDoh = true,
  }) async {
    final uri = Uri.parse(url);
    final mergedHeaders = <String, String>{
      'User-Agent': defaultUserAgent,
      ...?headers,
    };

    Object? lastError;
    http.Response? lastResponse;
    final clients = preferDoh
        ? <http.Client>[DohHttpClient.instance, NativeHttpClient.instance]
        : <http.Client>[NativeHttpClient.instance, DohHttpClient.instance];

    for (var attempt = 0; attempt < maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(Duration(milliseconds: 350 * attempt));
      }
      final client = clients[attempt % clients.length];
      try {
        final res = await client
            .post(uri, headers: mergedHeaders, body: body)
            .timeout(timeout);
        lastResponse = res;
        if (res.statusCode >= 500 && attempt + 1 < maxAttempts) {
          continue;
        }
        return res;
      } catch (e) {
        lastError = e;
        if (!_isRetryableError(e) && attempt + 1 >= maxAttempts) rethrow;
      }
    }

    if (lastResponse != null) return lastResponse;
    throw lastError ?? Exception('POST request failed for $url');
  }

  /// Syntactic validation that [url] is a direct media/playlist URL rather than
  /// an empty string or HTML embed page.
  static bool isLikelyPlayableUrl(String url) {
    final clean = url.trim();
    if (clean.isEmpty) return false;
    final uri = Uri.tryParse(clean);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      return false;
    }
    if (_embedPagePattern.hasMatch(clean)) return false;
    return _mediaExtensionPattern.hasMatch(clean) || _knownMediaPathPattern.hasMatch(clean);
  }

  /// Lightweight live probe using a bounded byte-range GET (`bytes=0-1023`).
  ///
  /// Uses GET+Range instead of HEAD because Cloudflare R2 (Filedon) and several
  /// HLS/MP4 CDNs reject HEAD with HTTP 403 while serving GET 200/206 cleanly.
  static Future<bool> validateStream(
    VideoStream stream, {
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final url = stream.url.trim();
    final uri = Uri.tryParse(url);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      return false;
    }
    if (_embedPagePattern.hasMatch(url)) return false;

    final headers = <String, String>{
      'User-Agent': defaultUserAgent,
      ...?stream.customHeaders,
      'Range': 'bytes=0-1023',
    };

    for (final client in <http.Client>[NativeHttpClient.instance, DohHttpClient.instance]) {
      try {
        final req = http.Request('GET', uri)..headers.addAll(headers);
        final res = await client.send(req).timeout(timeout);
        final status = res.statusCode;
        final contentType = (res.headers['content-type'] ?? '').toLowerCase();

        // Read at most the first small chunk so large responses do not stall.
        final bytes = <int>[];
        await for (final chunk in res.stream.timeout(const Duration(seconds: 4))) {
          bytes.addAll(chunk);
          if (bytes.length >= 512) break;
        }

        if (status < 200 || status >= 300) {
          if (status == 416) return true; // Range not satisfiable on tiny valid file
          return false;
        }

        final head = String.fromCharCodes(bytes.take(256)).trimLeft().toLowerCase();
        if (head.startsWith('<!doctype html') ||
            head.startsWith('<html') ||
            head.startsWith('<head')) {
          return false;
        }
        if (contentType.contains('text/html') && !head.startsWith('#extm3u')) {
          return false;
        }
        return true;
      } catch (e) {
        Logs.app.log('<STREAM-VALIDATE> probe error for ${stream.server} (${uri.host}): $e');
      }
    }
    return false;
  }

  /// Validates a list of candidate [streams] concurrently (bounded) and returns
  /// validated playable streams first, preserving relative quality/server order.
  /// If all probes fail due to transient/strict CDN checks, returns syntactically
  /// valid streams rather than dropping everything blindly unless [dropInvalid] is true.
  static Future<List<VideoStream>> filterAndRankStreams(
    List<VideoStream> streams, {
    bool dropInvalid = false,
    int maxProbe = 6,
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (streams.isEmpty) return const [];

    final seen = <String>{};
    final deduped = <VideoStream>[];
    for (final s in streams) {
      if (s.url.trim().isEmpty || _embedPagePattern.hasMatch(s.url)) continue;
      if (seen.add(s.url)) deduped.add(s);
    }
    if (deduped.isEmpty) return const [];

    final toProbe = deduped.take(maxProbe).toList();
    final rest = deduped.skip(maxProbe).toList();

    final results = await Future.wait(
      toProbe.map((s) => validateStream(s, timeout: timeout)),
    );

    final valid = <VideoStream>[];
    final failed = <VideoStream>[];
    for (var i = 0; i < toProbe.length; i++) {
      if (results[i]) {
        valid.add(toProbe[i]);
      } else {
        failed.add(toProbe[i]);
      }
    }

    if (valid.isNotEmpty) {
      return [...valid, ...rest];
    }
    return dropInvalid ? rest : [...deduped];
  }
}
