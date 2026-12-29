import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

/// Each provider owns a separate client, including its Retry-After window.
class MusicHttpClient {
  MusicHttpClient(http.Client? client) : _client = client;

  http.Client? _client;
  final _random = Random();
  DateTime? _retryAfter;
  bool _closed = false;

  Future<http.Response> get(
    Uri uri, {
    required Map<String, String> headers,
    required bool Function(http.Response) retryable,
    bool followRedirects = true,
  }) async {
    for (var attempt = 0; ; attempt++) {
      if (_closed) throw http.ClientException('Client closed');
      final until = _retryAfter;
      if (until != null && DateTime.now().isBefore(until)) {
        throw const MusicRateLimitException();
      }
      var delay = Duration(
        milliseconds: (250 << attempt) + _random.nextInt(100),
      );
      final abort = Completer<void>();
      final request =
          http.AbortableRequest('GET', uri, abortTrigger: abort.future)
            ..followRedirects = followRedirects
            ..headers.addAll(headers);
      try {
        final client = _client ??= http.Client();
        final response = await client
            .send(request)
            .then(http.Response.fromStream)
            .timeout(
              const Duration(seconds: 5),
              onTimeout: () {
                abort.complete();
                throw TimeoutException('Music metadata request timed out');
              },
            );
        if (!retryable(response)) return response;
        final wait = _serverDelay(response.headers['retry-after']);
        if (wait != null && wait > Duration.zero) {
          final deadline = DateTime.now().add(wait);
          if (_retryAfter == null || _retryAfter!.isBefore(deadline))
            _retryAfter = deadline;
          if (wait > const Duration(seconds: 2)) return response;
          if (wait > delay)
            delay = wait + Duration(milliseconds: _random.nextInt(150));
        }
        if (attempt == 2) return response;
      } on TimeoutException {
        if (attempt == 2) rethrow;
      } on http.RequestAbortedException {
        rethrow;
      } on http.ClientException {
        if (attempt == 2 || _closed) rethrow;
      } on SocketException {
        if (attempt == 2 || _closed) rethrow;
      }
      await Future<void>.delayed(delay);
    }
  }

  static Duration? _serverDelay(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value);
    if (seconds != null) return Duration(seconds: seconds.clamp(0, 86400));
    try {
      return HttpDate.parse(value).difference(DateTime.now());
    } on HttpException {
      return null;
    } on FormatException {
      return null;
    }
  }

  void dispose() {
    _closed = true;
    _client?.close();
  }
}

class MusicRateLimitException implements Exception {
  const MusicRateLimitException();
}
