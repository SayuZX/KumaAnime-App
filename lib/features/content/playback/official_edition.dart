import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../models/content.dart';

// Only distributor title pages, never login pages, redirects or media URLs.
final _titlePaths = <String, RegExp>{
  'www.netflix.com': RegExp(r'^/(?:[a-z]{2}(?:-[a-z]{2})?/)?title/\d+/?$'),
  'www.iq.com': RegExp(r'^/(?:album|play)/[^/]+/?$'),
  'wetv.vip': RegExp(r'^/(?:[a-z]{2}/)?play/[^/]+(?:/[^/]+)?/?$'),
  'www.viki.com': RegExp(r'^/tv/\d+c(?:-[^/]+)?/?$'),
  'www.vidio.com': RegExp(r'^/premier/\d+(?:-[^/]+)?/?$'),
  'www.viu.com': RegExp(r'^/ott/[^/]+/[^/]+/vod/\d+(?:/[^/]+)?/?$'),
  'www.gmm-tv.com': RegExp(r'^/contents/(?:episode/)?[a-zA-Z0-9]+/?$'),
  'v.qq.com': RegExp(r'^/detail/[a-zA-Z0-9]/[a-zA-Z0-9]+\.html$'),
  'v.youku.com': RegExp(r'^/v_nextstage/id_[a-zA-Z0-9]+\.html$'),
};
final _unsafe = RegExp(r'[\x00-\x20\x7f\\]|%(?:00|0a|0d|2f|5c)', caseSensitive: false);
final _showId = RegExp(r'^tvmaze:([1-9]\d{0,9})$');

String? _titlePage(String value) {
  if (value.isEmpty || value.length > 2048 || _unsafe.hasMatch(value)) return null;
  final uri = Uri.tryParse(value);
  if (uri == null || uri.scheme != 'https' || uri.userInfo.isNotEmpty ||
      uri.authority != uri.host || !_titlePaths.containsKey(uri.host) ||
      !_titlePaths[uri.host]!.hasMatch(uri.path)) {
    return null;
  }
  return 'https://${uri.host}${uri.path}';
}

bool approvedEditionUrl(String value) => _titlePage(value) == value;

/// Older catalog responses lack officialUrl. Only re-check the same TVmaze
/// record, never search by title or pass a distributor page to media_kit.
Future<String?> officialEdition(
  ContentItem item, {
  Future<void>? abortTrigger,
  http.Client? client,
}) async {
  final id = _showId.firstMatch(item.id)?.group(1);
  if (id == null || item.provider != 'tvmaze' || item.data['kind'] != 'series' ||
      item.data['playable'] != false ||
      !item.strings('collections').contains('asian-drama')) {
    return null;
  }
  if (item.data.containsKey('officialUrl')) return _titlePage(item.text('officialUrl'));
  final connection = client ?? http.Client();
  final cancel = Completer<void>();
  final timer = Timer(const Duration(seconds: 5), cancel.complete);
  final signal = abortTrigger == null
      ? cancel.future
      : Future.any([abortTrigger, cancel.future]);
  try {
    return await Future.any([
      _lookup(connection, item, id, signal),
      signal.then<String?>((_) => null),
    ]);
  } on http.ClientException {
    return null;
  } on IOException {
    return null;
  } on FormatException {
    return null;
  } finally {
    timer.cancel();
    if (client == null) connection.close();
  }
}

Future<String?> _lookup(
  http.Client client,
  ContentItem item,
  String id,
  Future<void> cancel,
) async {
  const maxBytes = 64 * 1024;
  final request = http.AbortableRequest(
    'GET',
    Uri.https('api.tvmaze.com', '/shows/$id'),
    abortTrigger: cancel,
  )..followRedirects = false;
  final response = await client.send(request);
  if (response.statusCode != 200 || (response.contentLength ?? 0) > maxBytes) {
    await response.stream.listen(null).cancel();
    return null;
  }
  final bytes = BytesBuilder(copy: false);
  await for (final part in response.stream) {
    if (bytes.length + part.length > maxBytes) return null;
    bytes.add(part);
  }
  final show = jsonDecode(utf8.decode(bytes.takeBytes()));
  if (show is! Map || show['id'] != int.parse(id) ||
      show['name'] is! String || show['officialSite'] is! String ||
      ![item.title, item.originalTitle, ...item.aliases].contains(show['name'])) {
    return null;
  }
  return _titlePage(show['officialSite'] as String);
}
