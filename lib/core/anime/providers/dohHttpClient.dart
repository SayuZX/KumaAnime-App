import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:kumaanime/core/app/logging.dart';

class DohResolver {
  DohResolver._();

  static const _endpoints = [
    'https://1.1.1.1/dns-query',
    'https://8.8.8.8/resolve',
    'https://1.0.0.1/dns-query',
    'https://8.8.4.4/resolve',
  ];

  static const _timeout = Duration(seconds: 4);
  static final Map<String, (InternetAddress, DateTime)> _cache = {};
  static final Map<String, Future<InternetAddress?>> _inflight = {};

  static Future<InternetAddress?> resolve(String host) {
    final literal = InternetAddress.tryParse(host);
    if (literal != null) return Future.value(literal);
    final key = host.toLowerCase();
    final hit = _cache[key];
    if (hit != null && hit.$2.isAfter(DateTime.now())) return Future.value(hit.$1);
    return _inflight[key] ??= _lookup(key).whenComplete(() {
      _inflight.remove(key);
    });
  }

  static Future<(InternetAddress, int)?> _queryOne(HttpClient client, String endpoint, String host) async {
    try {
      final uri = Uri.parse('$endpoint?name=${Uri.encodeQueryComponent(host)}&type=A');
      final req = await client.getUrl(uri).timeout(_timeout);
      req.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final res = await req.close().timeout(_timeout);
      final body = await res.transform(utf8.decoder).join().timeout(_timeout);
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['Answer'] is! List) return null;
      for (final answer in (decoded['Answer'] as List).whereType<Map>()) {
        if (answer['type'] != 1) continue;
        final address = InternetAddress.tryParse('${answer['data']}');
        if (address == null) continue;
        final ttl = answer['TTL'] is int ? (answer['TTL'] as int).clamp(60, 3600) : 300;
        return (address, ttl);
      }
    } catch (_) {}
    return null;
  }

  static Future<InternetAddress?> _lookup(String host) async {
    final client = HttpClient()..connectionTimeout = _timeout;
    final completer = Completer<InternetAddress?>();
    var remaining = _endpoints.length;

    for (final endpoint in _endpoints) {
      unawaited(_queryOne(client, endpoint, host).then((hit) {
        if (hit != null && !completer.isCompleted) {
          _cache[host] = (hit.$1, DateTime.now().add(Duration(seconds: hit.$2)));
          completer.complete(hit.$1);
        } else {
          remaining--;
          if (remaining == 0 && !completer.isCompleted) {
            Logs.app.log('<DOH> no A record for $host');
            completer.complete(null);
          }
        }
      }));
    }

    try {
      return await completer.future.timeout(_timeout + const Duration(seconds: 1), onTimeout: () => null);
    } finally {
      client.close(force: true);
    }
  }
}

class DohHttpClient {
  DohHttpClient._();

  static http.Client? _client;

  static http.Client get instance => _client ??= IOClient(_buildHttpClient());

  static HttpClient _buildHttpClient() {
    return HttpClient()
      ..connectionTimeout = const Duration(seconds: 12)
      ..findProxy = ((_) => 'DIRECT')
      ..connectionFactory = _connect;
  }

  static Future<ConnectionTask<Socket>> _connect(Uri uri, String? proxyHost, int? proxyPort) async {
    final secure = uri.scheme == 'https';
    final port = uri.hasPort ? uri.port : (secure ? 443 : 80);
    final address = await DohResolver.resolve(uri.host);
    if (address == null) {
      return secure ? SecureSocket.startConnect(uri.host, port) : Socket.startConnect(uri.host, port);
    }
    final task = await Socket.startConnect(address, port);
    if (!secure) return task;
    final secured = task.socket.then<Socket>((raw) => SecureSocket.secure(raw, host: uri.host));
    return ConnectionTask.fromSocket(secured, task.cancel);
  }

  static Future<String?> resolveRedirect(Uri url, Map<String, String> headers, {int maxHops = 5}) async {
    var current = url;
    for (var hop = 0; hop < maxHops; hop++) {
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers.addAll({...headers, 'Range': 'bytes=0-0'});
      final response = await instance.send(request).timeout(const Duration(seconds: 15));
      final location = response.headers['location'];
      unawaited(response.stream.drain<void>().catchError((_) {}));
      if (response.isRedirect || (response.statusCode >= 300 && response.statusCode < 400)) {
        if (location == null || location.isEmpty) return null;
        current = current.resolve(location);
        continue;
      }
      if (response.statusCode == 200 || response.statusCode == 206) return current.toString();
      Logs.app.log('<DOH> redirect chain ended with HTTP ${response.statusCode} at $current');
      return null;
    }
    return null;
  }
}
