import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:http/http.dart' as http;

/// Each service owns a separate client, including its Retry-After window.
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
    Future<void>? abortTrigger,
    void Function()? onAttempt,
  }) async {
    var cancelled = false;
    Completer<void>? active;
    if (abortTrigger != null) {
      unawaited(
        abortTrigger.then((_) {
          cancelled = true;
          if (active?.isCompleted == false) active!.complete();
        }),
      );
      // Allow an already completed cancellation to beat the first dispatch.
      await Future<void>.value();
    }
    for (var attempt = 0; ; attempt++) {
      if (cancelled) throw http.RequestAbortedException();
      if (_closed) throw http.ClientException('Client closed');
      final until = _retryAfter;
      if (until != null && DateTime.now().isBefore(until)) {
        throw const MusicRateLimitException();
      }
      var delay = Duration(
        milliseconds: (250 << attempt) + _random.nextInt(100),
      );
      final abort = active = Completer<void>();
      final request =
          http.AbortableRequest('GET', uri, abortTrigger: abort.future)
            ..followRedirects = followRedirects
            ..headers.addAll(headers);
      try {
        final client = _client ??= http.Client();
        onAttempt?.call();
        final sent = client.send(request).then(http.Response.fromStream);
        // AbortableRequest cancels IO; the race also releases callers when
        // the platform adapter has already begun decoding the response.
        final received = abortTrigger == null
            ? sent
            : Future.any<http.Response>([
                sent,
                abort.future.then<http.Response>(
                  (_) => throw http.RequestAbortedException(),
                ),
              ]);
        final response = await received.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            if (!abort.isCompleted) abort.complete();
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
      if (cancelled) throw http.RequestAbortedException();
      if (abortTrigger == null) {
        await Future<void>.delayed(delay);
      } else {
        final wake = active = Completer<void>();
        final timer = Timer(delay, wake.complete);
        await wake.future;
        timer.cancel();
      }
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
