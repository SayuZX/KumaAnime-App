import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class AppsScriptClient {
  AppsScriptClient._();

  static const int _maxRedirects = 5;
  static const int _maxAttempts = 3;
  static const Duration _retryBackoff = Duration(milliseconds: 400);

  static Future<http.Response> postJson(
    String endpoint,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 45),
    http.Client? client,
  }) async {
    http.Response? last;
    for (var attempt = 0; attempt < _maxAttempts; attempt++) {
      if (attempt > 0) {
        await Future<void>.delayed(_retryBackoff * attempt);
      }
      final result = await _send(endpoint, payload, timeout, client);
      if (!_isTransient(result)) return result;
      last = result;
    }
    return last!;
  }

  static Future<http.Response> _send(
    String endpoint,
    Map<String, dynamic> payload,
    Duration timeout,
    http.Client? shared,
  ) async {
    final body = jsonEncode(payload);
    final client = shared ?? http.Client();
    try {
      final request = http.Request('POST', Uri.parse(endpoint))
        ..followRedirects = false
        ..headers['Content-Type'] = 'application/json'
        ..headers['Accept'] = 'application/json'
        ..headers['Content-Length'] = utf8.encode(body).length.toString()
        ..body = body;
      var result = await http.Response.fromStream(
        await client.send(request).timeout(timeout),
      );
      var target = Uri.parse(endpoint);
      for (
        var hop = 0;
        hop < _maxRedirects && _isRedirect(result.statusCode);
        hop++
      ) {
        final location = _locationOf(result);
        if (location == null || location.isEmpty) return result;
        target = target.resolve(location);
        final redirect = http.Request('GET', target)
          ..followRedirects = false
          ..headers['Accept'] = 'application/json';
        result = await http.Response.fromStream(
          await client.send(redirect).timeout(timeout),
        );
      }
      return result;
    } finally {
      if (shared == null) client.close();
    }
  }

  /// Apps Script intermittently answers a freshly issued redirect with an HTML
  /// error page instead of the script's JSON. Retrying from the /exec entry
  /// point mints a new redirect and succeeds.
  static bool _isTransient(http.Response response) {
    final code = response.statusCode;
    if (code != 404 &&
        code != 405 &&
        code != 500 &&
        code != 502 &&
        code != 503) {
      return false;
    }
    return response.body.trimLeft().startsWith('<');
  }

  static bool _isRedirect(int code) =>
      code == 301 || code == 302 || code == 303 || code == 307 || code == 308;

  static String? _locationOf(http.Response response) {
    for (final entry in response.headers.entries) {
      if (entry.key.toLowerCase() == 'location') return entry.value;
    }
    return null;
  }
}
