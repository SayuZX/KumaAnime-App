part of 'download_manager.dart';

/// Dart streams run in the foreground for private and charging-only downloads,
/// and on desktop where the OS has no native background queue.
Future<void> _streamDownload(
  _Job job,
  HttpClient Function() clientFactory,
) async {
  for (var attempt = 0; ; attempt++) {
    job.checkStopped();
    final client = job.client = clientFactory()
      ..autoUncompress = false
      ..connectionTimeout = _timeout;
    try {
      await _receive(job, client);
      return;
    } on Exception catch (error) {
      job.checkStopped();
      if (attempt >= _retries ||
          !(error is SocketException ||
              error is HttpException ||
              error is TimeoutException)) {
        rethrow;
      }
    } finally {
      job.request = null;
      client.close(force: true);
      job.client = null;
    }
    await Future.any([
      Future<void>.delayed(Duration(seconds: 1 << attempt)),
      job.stop.future,
    ]);
  }
}

Future<void> _receive(_Job job, HttpClient client) async {
  var offset = await job.target.exists() ? await job.target.length() : 0;
  if (offset == job.size) return;
  job.checkStopped();
  final request = await Future.any<HttpClientRequest>([
    client.getUrl(job.url).timeout(_timeout),
    job.stop.future.then<HttpClientRequest>(
      (_) => throw UpdateFailure(job.cancelled ? 'cancelled' : 'paused'),
    ),
  ]);
  job.request = request;
  request.followRedirects = false;
  job.headers.forEach(request.headers.set);
  request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
  if (offset > 0) {
    request.headers.set(HttpHeaders.rangeHeader, 'bytes=$offset-');
  }
  job.checkStopped();
  final response = await request.close().timeout(_timeout);
  final status = response.statusCode;
  if (status == HttpStatus.ok) {
    // Origins that ignore Range return the complete file. Never append it.
    offset = 0;
  } else if (status == HttpStatus.partialContent) {
    final range = response.headers.value(HttpHeaders.contentRangeHeader);
    if (range != 'bytes $offset-${job.size - 1}/${job.size}') {
      throw const UpdateFailure('verification');
    }
  } else if (status == HttpStatus.requestedRangeNotSatisfiable && offset > 0) {
    await job.target.delete();
    throw const HttpException('Stale partial transfer');
  } else if (status == HttpStatus.unauthorized ||
      status == HttpStatus.forbidden) {
    throw const UpdateFailure('unauthorized');
  } else if ((status == HttpStatus.notFound || status == HttpStatus.gone) &&
      job.url.path.endsWith('.patch')) {
    throw const UpdateFailure('patchUnavailable');
  } else if (status == 408 || status == 429 || status >= 500) {
    throw HttpException('Temporary download error ($status)');
  } else {
    throw StateError('Download refused ($status)');
  }
  final encoding = response.headers.value(HttpHeaders.contentEncodingHeader);
  if ((encoding != null && encoding.toLowerCase() != 'identity') ||
      (response.contentLength >= 0 &&
          response.contentLength != job.size - offset)) {
    throw const UpdateFailure('verification');
  }

  job.checkStopped();
  final file = await job.target.open(
    mode: offset == 0 ? FileMode.write : FileMode.append,
  );
  var received = offset;
  var sample = offset;
  final clock = Stopwatch()..start();
  try {
    if (offset > 0) job.onProgress(offset, 0);
    await for (final chunk in response.timeout(_timeout)) {
      job.checkStopped();
      if (received + chunk.length > job.size) {
        throw const UpdateFailure('verification');
      }
      await file.writeFrom(chunk);
      received += chunk.length;
      final elapsed = clock.elapsedMilliseconds;
      if (elapsed >= 200 || sample == offset) {
        job.onProgress(
          received,
          elapsed == 0 ? 0 : (received - sample) * 1000 / elapsed,
        );
        clock.reset();
        sample = received;
      }
    }
  } finally {
    await file.close();
  }
  job.checkStopped();
  if (received != job.size) throw const HttpException('Interrupted download');
}
