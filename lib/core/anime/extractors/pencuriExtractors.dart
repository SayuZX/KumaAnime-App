import 'dart:convert';
import 'dart:math';

import 'package:html/parser.dart' as html;
import 'package:http/http.dart' as http;
import 'package:js_unpack/js_unpack.dart' as js_unpack_lib;
import 'package:kumaanime/core/anime/providers/dohHttpClient.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

const _ua = StreamResilience.defaultUserAgent;

const pencuriSiteReferer = 'https://ww44.pencurimovie.baby/';

const _requestTimeout = Duration(seconds: 15);

Future<http.Response> _get(String url, {Map<String, String> headers = const {}}) {
  return StreamResilience.get(
    url,
    headers: headers,
    timeout: _requestTimeout,
    maxAttempts: 2,
    preferDoh: false,
  );
}

String _originOf(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null || uri.host.isEmpty) return '';
  return '${uri.scheme}://${uri.host}';
}

bool _looksPlayable(String url) {
  final low = url.toLowerCase();
  return low.contains('.m3u8') || low.contains('.mp4') || low.contains('.mkv') || low.contains('.webm');
}

String _resolveUrl(String url, String base) {
  if (url.startsWith('http')) return url;
  if (url.startsWith('//')) return 'https:$url';
  try {
    return Uri.parse(base).resolve(url).toString();
  } catch (_) {
    return url;
  }
}

String _qualityFromText(String? text, {String fallback = 'HD'}) {
  if (text == null) return fallback;
  final m = RegExp(r'(2160|1440|1080|720|480|360)p', caseSensitive: false).firstMatch(text);
  return m == null ? fallback : '${m.group(1)}p';
}

String? _titleOf(String body) {
  final m = RegExp(r'<title>([^<]*)</title>', caseSensitive: false).firstMatch(body);
  return m?.group(1)?.trim();
}

VideoStream _stream(String url, String server, String quality, Map<String, String> headers) => VideoStream(
      quality: quality,
      url: url,
      server: server,
      backup: false,
      customHeaders: {'User-Agent': _ua, ...headers},
    );

List<VideoStream> _parseSourcesBlock(String body, String pageUrl, String server) {
  final list = <VideoStream>[];
  final blockMatch = RegExp(r'''sources\s*:\s*\[([^\]]+)\]''', dotAll: true).firstMatch(body);
  if (blockMatch == null) return list;
  final block = blockMatch.group(1)!;
  for (final m in RegExp(r'''["']?file["']?\s*:\s*["']([^"']+)["']''').allMatches(block)) {
    var u = m.group(1)!.replaceAll(r'\/', '/');
    if (u.startsWith('//')) u = 'https:$u';
    if (!_looksPlayable(u)) continue;
    u = _resolveUrl(u, pageUrl);
    final tail = block.substring(m.start, (m.start + 400).clamp(0, block.length));
    final label = RegExp(r'''["']?label["']?\s*:\s*["']([^"']+)["']''').firstMatch(tail)?.group(1) ?? _qualityFromText(u);
    list.add(_stream(u, server, label, {'Referer': pageUrl}));
  }
  return list;
}

List<VideoStream> _parseDirectLinks(String body, String pageUrl, String server) {
  final found = <String, VideoStream>{};
  final patterns = [
    RegExp(r'''https?:\\?/\\?/[^"'\s<>]+\.(?:m3u8|mp4)[^"'\s<>]*''', caseSensitive: false),
    RegExp(r'''["']?file["']?\s*:\s*["'](https?:[^"']+\.(?:m3u8|mp4)[^"']*)["']''', caseSensitive: false),
  ];
  for (final re in patterns) {
    for (final m in re.allMatches(body)) {
      var u = (m.groupCount >= 1 && m.group(1) != null ? m.group(1) : m.group(0))!.replaceAll(r'\/', '/');
      if (u.startsWith('//')) u = 'https:$u';
      if (u.contains('googleusercontent')) continue;
      u = _resolveUrl(u, pageUrl);
      if (!_looksPlayable(u) || u.length < 20) continue;
      found.putIfAbsent(u, () => _stream(u, server, _qualityFromText(u), {'Referer': pageUrl}));
    }
  }
  return found.values.toList();
}

List<VideoStream> _tryJsUnpack(String body, String pageUrl, String server) {
  final out = <VideoStream>[];
  final packRe = RegExp(r'''eval\(function\(p,a,c,k,e,d\)''');
  for (final m in packRe.allMatches(body)) {
    try {
      final end = body.indexOf('.split(\'|\')', m.start);
      if (end < 0 || end - m.start > 60000) continue;
      final close = body.indexOf(')', end + 11);
      if (close < 0) continue;
      final packed = body.substring(m.start, close + 1);
      final unpacked = js_unpack_lib.JsUnpack(packed).unpack();
      if (unpacked.isEmpty) continue;
      out.addAll(_parseSourcesBlock(unpacked, pageUrl, server));
      if (out.isEmpty) out.addAll(_parseDirectLinks(unpacked, pageUrl, server));
    } catch (_) {}
  }
  return out;
}

List<VideoStream> _scanAll(String body, String pageUrl, String server) {
  final sources = _parseSourcesBlock(body, pageUrl, server);
  if (sources.isNotEmpty) return sources;
  final unpacked = _tryJsUnpack(body, pageUrl, server);
  if (unpacked.isNotEmpty) return unpacked;
  return _parseDirectLinks(body, pageUrl, server);
}

Future<List<VideoStream>> extractDood(String pageUrl, String server) async {
  final origin = _originOf(pageUrl);
  if (origin.isEmpty) return [];
  final page = await _get(pageUrl, headers: {
    'Referer': pencuriSiteReferer,
    'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
  });
  final body = page.body;
  final md5Path = RegExp(r'''/pass_md5/[^"'\s<>]+''').firstMatch(body)?.group(0);
  if (md5Path == null) return [];
  final token = RegExp(r'''[?&]token=([A-Za-z0-9]+)''').firstMatch(body)?.group(1) ?? md5Path.split('/').last;
  final md5Res = await _get('$origin$md5Path', headers: {'Referer': pageUrl, 'X-Requested-With': 'XMLHttpRequest'});
  final base = md5Res.body.trim();
  if (!base.startsWith('http') || base.contains('<')) return [];
  const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
  final rnd = Random();
  final suffix = List.generate(10, (_) => chars[rnd.nextInt(chars.length)]).join();
  final url = '$base$suffix?token=$token&expiry=${DateTime.now().millisecondsSinceEpoch}';
  return [
    _stream(url, server, _qualityFromText(_titleOf(body)), {'Referer': '$origin/', 'Origin': origin}),
  ];
}

String _voeDecode(String encoded) {
  final rot = String.fromCharCodes(encoded.codeUnits.map((c) {
    if (c >= 65 && c <= 90) return (c - 65 + 13) % 26 + 65;
    if (c >= 97 && c <= 122) return (c - 97 + 13) % 26 + 97;
    return c;
  }));
  var cleaned = rot;
  for (final p in const ['@\$', '^^', '~@', '%?', '*~', '!!', '#&']) {
    cleaned = cleaned.replaceAll(p, '_');
  }
  cleaned = cleaned.replaceAll('_', '');
  final first = latin1.decode(base64.decode(base64.normalize(cleaned)));
  final shifted = String.fromCharCodes(first.codeUnits.map((c) => c - 3)).split('').reversed.join();
  return utf8.decode(base64.decode(base64.normalize(shifted)));
}

Future<List<VideoStream>> extractVoe(String pageUrl, String server) async {
  var current = pageUrl;
  var body = '';
  for (var hop = 0; hop < 4; hop++) {
    final res = await _get(current, headers: {'Referer': hop == 0 ? pencuriSiteReferer : pageUrl});
    body = res.body;
    final redirect = RegExp(r'''window\.location\.href\s*=\s*['"](https?://[^'"]+)['"]''').firstMatch(body);
    if (redirect == null) break;
    current = redirect.group(1)!;
  }
  final referer = {'Referer': '${_originOf(current)}/'};
  final quality = _qualityFromText(_titleOf(body));
  final jsonBlock = RegExp(r'''<script type="application/json">\s*(\[.*?\])\s*</script>''', dotAll: true).firstMatch(body);
  if (jsonBlock != null) {
    try {
      final arr = jsonDecode(jsonBlock.group(1)!);
      if (arr is List && arr.isNotEmpty && arr.first is String) {
        final config = jsonDecode(_voeDecode(arr.first as String));
        if (config is Map) {
          final out = <VideoStream>[];
          final hls = config['source'];
          if (hls is String && hls.startsWith('http')) out.add(_stream(hls, server, 'Auto', referer));
          final mp4 = config['direct_access_url'];
          if (mp4 is String && mp4.startsWith('http')) out.add(_stream(mp4, server, quality, referer));
          if (out.isNotEmpty) return out;
        }
      }
    } catch (_) {}
  }
  final hls = RegExp(r'''["']hls["']\s*[:=]\s*["'](https?://[^"']+)["']''').firstMatch(body)?.group(1);
  if (hls != null) return [_stream(hls.replaceAll(r'\/', '/'), server, 'Auto', referer)];
  return _scanAll(body, current, server);
}

String _evalStreamtapeExpr(String expr) {
  final buffer = StringBuffer();
  final partRe = RegExp(r'''(['"])((?:(?!\1).)*)\1\s*\)?((?:\s*\.substring\(\s*\d+\s*(?:,\s*\d+\s*)?\))*)''');
  final subRe = RegExp(r'''\.substring\(\s*(\d+)\s*(?:,\s*(\d+)\s*)?\)''');
  for (final m in partRe.allMatches(expr)) {
    var str = m.group(2) ?? '';
    for (final s in subRe.allMatches(m.group(3) ?? '')) {
      final start = int.parse(s.group(1)!).clamp(0, str.length);
      final end = s.group(2) == null ? str.length : int.parse(s.group(2)!).clamp(start, str.length);
      str = str.substring(start, end);
    }
    buffer.write(str);
  }
  return buffer.toString();
}

Future<List<VideoStream>> extractStreamtape(String pageUrl, String server) async {
  final res = await StreamResilience.get(
    pageUrl,
    headers: {'Referer': pencuriSiteReferer},
    timeout: _requestTimeout,
    maxAttempts: 2,
    preferDoh: true,
  );
  final body = res.body;
  final quality = _qualityFromText(_titleOf(body));
  final matches = RegExp(r'''getElementById\(\s*['"]([a-z]*link)['"]\s*\)\.innerHTML\s*=\s*([^;]+);''')
      .allMatches(body)
      .toList()
    ..sort((a, b) => (a.group(1) == 'robotlink' ? 0 : 1).compareTo(b.group(1) == 'robotlink' ? 0 : 1));
  final tried = <String>{};
  for (final m in matches) {
    final path = _evalStreamtapeExpr(m.group(2)!).trim().replaceFirst(RegExp(r'^(https?:)?/+'), '');
    if (!RegExp(r'^streamtape\.[a-z]{2,6}/get_video\?id=').hasMatch(path) || !tried.add(path)) continue;
    final url = 'https://$path${path.contains('stream=') ? '' : '&stream=1'}';
    try {
      final direct = await DohHttpClient.resolveRedirect(Uri.parse(url), {'User-Agent': _ua, 'Referer': pageUrl});
      if (direct != null) return [_stream(direct, server, _qualityFromText(Uri.decodeFull(direct), fallback: quality), {'Referer': pageUrl})];
    } catch (_) {}
  }
  return _scanAll(body, pageUrl, server);
}

Future<List<VideoStream>> extractMixdrop(String pageUrl, String server) async {
  final res = await _get(pageUrl, headers: {'Referer': pencuriSiteReferer});
  final body = res.body;
  final unpacked = <String>[body];
  for (final m in RegExp(r'''eval\(function\(p,a,c,k,e,d\)''').allMatches(body)) {
    try {
      final end = body.indexOf('.split(\'|\')', m.start);
      final close = end < 0 ? -1 : body.indexOf(')', end + 11);
      if (close > 0) unpacked.add(js_unpack_lib.JsUnpack(body.substring(m.start, close + 1)).unpack());
    } catch (_) {}
  }
  for (final text in unpacked) {
    final wurl = RegExp(r'''MDCore\.wurl\s*=\s*["']([^"']+)["']''').firstMatch(text)?.group(1);
    if (wurl != null) {
      final u = wurl.startsWith('//') ? 'https:$wurl' : wurl;
      return [_stream(u, server, 'HD', {'Referer': '${_originOf(pageUrl)}/'})];
    }
  }
  return _scanAll(body, pageUrl, server);
}

Future<List<VideoStream>> extractGeneric(String pageUrl, String server) async {
  final res = await _get(pageUrl, headers: {'Referer': pencuriSiteReferer});
  final body = res.body;
  final direct = _scanAll(body, pageUrl, server);
  if (direct.isNotEmpty) return direct;
  for (final script in html.parse(body).querySelectorAll('script')) {
    final inner = script.innerHtml;
    if (inner.length < 30) continue;
    final found = _scanAll(inner, pageUrl, server);
    if (found.isNotEmpty) return found;
  }
  return [];
}

enum PencuriHost { dood, voe, streamtape, mixdrop, hgcloud, generic }

PencuriHost pencuriHostOf(String url, [String hint = '']) {
  final h = '${Uri.tryParse(url)?.host.toLowerCase() ?? ''} ${hint.toLowerCase()}';
  if (RegExp(r'dsvplay|ds2play|playmogo|dood|d000d|do0od').hasMatch(h)) return PencuriHost.dood;
  if (RegExp(r'voe|johnfullwonder').hasMatch(h)) return PencuriHost.voe;
  if (h.contains('streamtape') || h.contains('tapecontent')) return PencuriHost.streamtape;
  if (h.contains('mixdrop')) return PencuriHost.mixdrop;
  if (RegExp(r'hgcloud|hglink').hasMatch(h)) return PencuriHost.hgcloud;
  return PencuriHost.generic;
}

Future<List<VideoStream>> extractByHost(String pageUrl, String serverHint) async {
  switch (pencuriHostOf(pageUrl, serverHint)) {
    case PencuriHost.dood:
      return extractDood(pageUrl, serverHint);
    case PencuriHost.voe:
      return extractVoe(pageUrl, serverHint);
    case PencuriHost.streamtape:
      return extractStreamtape(pageUrl, serverHint);
    case PencuriHost.mixdrop:
      return extractMixdrop(pageUrl, serverHint);
    case PencuriHost.hgcloud:
      return const [];
    case PencuriHost.generic:
      return extractGeneric(pageUrl, serverHint);
  }
}
