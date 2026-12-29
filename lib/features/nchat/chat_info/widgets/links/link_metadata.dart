import 'dart:async';
import 'dart:convert';
import 'dart:io' hide BytesBuilder;
import 'dart:typed_data' show BytesBuilder;

import 'package:html/parser.dart' as html;
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

class NChatLinkMetadata {
  const NChatLinkMetadata({
    this.title = '',
    this.description = '',
    this.image,
    this.icon,
  });
  final String title;
  final String description;
  final Uri? image, icon;

  factory NChatLinkMetadata.parse(Uri page, String document) {
    final head = html.parse(document).head;
    if (head == null) return const NChatLinkMetadata();
    String text(String? value, int limit) {
      final clean = (value ?? '')
          .replaceAll(RegExp(r'[\x00-\x1f\u202a-\u202e\u2066-\u2069]+'), ' ')
          .trim();
      return clean.length > limit ? clean.substring(0, limit) : clean;
    }

    String? meta(String key) => head
        .querySelector('meta[property="$key"],meta[name="$key"]')
        ?.attributes['content'];
    Uri? asset(String? url) {
      if (url == null || url.trim().isEmpty) return null;
      final ref = Uri.tryParse(url.trim());
      if (ref == null) return null;
      final uri = safeMediaUri(page.resolveUri(ref).toString());
      return uri?.port == 443 ? uri : null;
    }

    return NChatLinkMetadata(
      title: text(
        meta('og:title') ??
            meta('twitter:title') ??
            head.querySelector('title')?.text,
        180,
      ),
      description: text(meta('og:description') ?? meta('description'), 400),
      image: asset(
        meta('og:image:secure_url') ??
            meta('og:image') ??
            meta('twitter:image'),
      ),
      icon: asset(
        head.querySelector('link[rel~="icon"]')?.attributes['href'] ??
            '/favicon.ico',
      ),
    );
  }
}

/// Fetch on this device only. Pin the validated public address for the socket,
/// keep TLS host verification, send no cookies and never follow a redirect.
final class LinkMetadataCache {
  static const _limit = 128 * 1024;
  static const _timeout = Duration(seconds: 5);
  static final _entries =
      <
        (String, String, Uri),
        ({DateTime until, Future<NChatLinkMetadata> data})
      >{};
  static final _requests = <HttpClient>{};
  static const _maxRequests = 4;
  static final _waiting = <Completer<void>>[];
  static String? _owner;

  static Future<NChatLinkMetadata> load(String room, Uri uri) {
    final uid = storageOwner;
    if (uid != _owner) {
      _entries.clear();
      for (final request in _requests) {
        request.close(force: true);
      }
      _owner = uid;
    }
    if (uid == null ||
        uri.scheme != 'https' ||
        uri.port != 443 ||
        uri.host == 'n.chat' ||
        safeMediaUri(uri.toString()) == null)
      return Future.value(const NChatLinkMetadata());
    final key = (uid, room, uri.removeFragment());
    final cached = _entries[key];
    if (cached != null && cached.until.isAfter(DateTime.now()))
      return cached.data;
    if (_entries.length >= 256) _entries.remove(_entries.keys.first);
    final request = _fetch(uid, uri.removeFragment());
    _entries[key] = (
      until: DateTime.now().add(const Duration(minutes: 30)),
      data: request,
    );
    return request;
  }

  static Future<NChatLinkMetadata> _fetch(String uid, Uri uri) async {
    const empty = NChatLinkMetadata();
    if (_requests.length >= _maxRequests) {
      final ready = Completer<void>();
      _waiting.add(ready);
      await ready.future;
    }
    final client = HttpClient()..connectionTimeout = _timeout;
    _requests.add(client);
    final deadline = Timer(_timeout * 2, () => client.close(force: true));
    try {
      if (uid != storageOwner || NChatUsage.instance.background) return empty;
      client.findProxy = (_) => 'DIRECT';
      client.connectionFactory = connectPublicMedia;
      final request = await client.getUrl(uri).timeout(_timeout);
      request.followRedirects = false;
      request.headers.set(HttpHeaders.acceptHeader, 'text/html');
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok ||
          response.headers.contentType?.mimeType != 'text/html')
        return empty;
      final bytes = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(_timeout)) {
        if (uid != storageOwner) return empty;
        NChatUsage.instance.transfer(
          uid,
          down: chunk.length,
          kind: TrafficKind.media,
        );
        final remaining = _limit - bytes.length;
        bytes.add(
          chunk.length > remaining ? chunk.sublist(0, remaining) : chunk,
        );
        if (bytes.length >= _limit) break;
      }
      return NChatLinkMetadata.parse(
        uri,
        utf8.decode(bytes.takeBytes(), allowMalformed: true),
      );
    } on IOException {
      return empty;
    } on TimeoutException {
      return empty;
    } on FormatException {
      return empty;
    } on StateError {
      if (deadline.isActive && uid == storageOwner) rethrow;
      return empty;
    } finally {
      deadline.cancel();
      _requests.remove(client);
      client.close(force: true);
      if (_waiting.isNotEmpty) _waiting.removeAt(0).complete();
    }
  }
}
