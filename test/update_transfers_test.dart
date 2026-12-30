import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/update/download/download_manager.dart';
import 'package:kumaanime/core/update/models/update_state.dart';

// Bypass Flutter's test-only HTTP 400 override for the loopback server.
class _Loopback extends HttpOverrides {}

void main() {
  late Directory root;
  late SecurityContext serverContext;
  late String pinnedCertificate;
  late HttpServer server;
  late DownloadManager downloads;
  late File target;
  const id = 'resource';
  const data = [10, 20, 30, 40, 50, 60];
  const prefix = [10, 20, 30];

  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('nova-transfer-');
    addTearDown(() => root.delete(recursive: true));
    // Generate a fresh test certificate instead of shipping a private key.
    await File('${root.path}/tls.cnf').writeAsString('''
[req]
distinguished_name=dn
x509_extensions=extensions
[dn]
[extensions]
subjectAltName=IP:127.0.0.1
''');
    final generated = await Process.run('openssl', [
      'req',
      '-x509',
      '-newkey',
      'rsa:2048',
      '-nodes',
      '-days',
      '1',
      '-subj',
      '/CN=localhost',
      '-config',
      'tls.cnf',
      '-keyout',
      'key.pem',
      '-out',
      'cert.pem',
    ], workingDirectory: root.path);
    expect(generated.exitCode, 0, reason: generated.stderr.toString());
    serverContext = SecurityContext()
      ..useCertificateChain('${root.path}/cert.pem')
      ..usePrivateKey('${root.path}/key.pem');
    pinnedCertificate = (await File(
      '${root.path}/cert.pem',
    ).readAsString()).trim();
  });

  DownloadManager makeManager() => DownloadManager(
    clientFactory: () {
      final client = _Loopback().createHttpClient(SecurityContext());
      client.findProxy = (_) => 'DIRECT';
      client.badCertificateCallback = (cert, host, port) =>
          host == '127.0.0.1' &&
          port == server.port &&
          cert.pem.trim() == pinnedCertificate;
      return client;
    },
  );

  setUp(() async {
    server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      serverContext,
    );
    downloads = makeManager();
    target = File('${root.path}/partial/$id.part');
  });

  tearDown(() async {
    await downloads.clearCache();
    await server.close(force: true);
    if (await target.exists()) await target.delete();
  });

  Future<void> start({
    void Function(int, double)? progress,
    Map<String, String> headers = const {},
  }) => downloads.download(
    id: id,
    url: Uri.parse('https://127.0.0.1:${server.port}/resource'),
    target: target,
    size: data.length,
    headers: headers,
    onProgress: progress ?? (_, _) {},
  );

  Matcher fails(String code) =>
      throwsA(isA<UpdateFailure>().having((e) => e.code, 'code', code));

  void resume(HttpRequest request) {
    expect(request.headers.value(HttpHeaders.rangeHeader), 'bytes=3-');
    final response = request.response;
    response.statusCode = HttpStatus.partialContent;
    response.headers.set(HttpHeaders.contentRangeHeader, 'bytes 3-5/6');
    response.add(data.sublist(3));
    unawaited(response.close());
  }

  test(
    'a queued transfer can be cancelled before opening a connection',
    () async {
      final firstBatch = Completer<void>();
      final requests = <HttpRequest>[];
      server.listen((request) {
        requests.add(request);
        if (requests.length == 3) firstBatch.complete();
      });
      Future<void> fetch(String key) => downloads.download(
        id: key,
        url: Uri.parse('https://127.0.0.1:${server.port}/$key'),
        target: File('${root.path}/$key.part'),
        size: data.length,
        headers: const {},
        onProgress: (_, _) {},
      );
      final running = Future.wait(['one', 'two', 'three'].map(fetch));
      final cancelled = expectLater(fetch('four'), fails('cancelled'));
      await firstBatch.future.timeout(const Duration(seconds: 5));
      await downloads.cancel('four').timeout(const Duration(seconds: 2));
      await cancelled;
      for (final request in requests) {
        request.response.add(data);
        unawaited(request.response.close());
      }
      await running;
      expect(
        requests.map((request) => request.uri.path),
        unorderedEquals(['/one', '/two', '/three']),
      );
      expect(await File('${root.path}/four.part').exists(), isFalse);
    },
  );

  test(
    'private downloads fail closed before contacting a cleartext endpoint',
    () async {
      await expectLater(
        downloads.download(
          id: id,
          url: Uri.parse('http://127.0.0.1:${server.port}/resource'),
          target: target,
          size: data.length,
          headers: const {'Authorization': 'Bearer private'},
          onProgress: (_, _) {},
        ),
        throwsArgumentError,
      );
      expect(await target.exists(), isFalse);
    },
  );

  test('retries a severed response from the last byte written', () async {
    var attempts = 0;
    server.listen((request) async {
      if (++attempts > 1) return resume(request);
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.write(
        'HTTP/1.1 200 OK\r\nContent-Length: 6\r\nConnection: close\r\n\r\n',
      );
      socket.add(prefix);
      await socket.close();
    });
    await start();
    expect(attempts, 2);
    expect(await target.readAsBytes(), data);
  });

  test(
    'pause persists a partial and a fresh manager resumes via Range',
    () async {
      final written = Completer<void>();
      server.listen((request) async {
        if (request.headers.value(HttpHeaders.rangeHeader) != null)
          return resume(request);
        request.response
          ..bufferOutput = false
          ..add(prefix);
        await request.response.flush();
      });
      final paused = expectLater(
        start(
          progress: (bytes, _) {
            if (bytes == prefix.length && !written.isCompleted)
              written.complete();
          },
        ),
        fails('paused'),
      );
      await written.future.timeout(const Duration(seconds: 5));
      await downloads.pause(id);
      await paused;
      expect(await target.readAsBytes(), prefix);
      downloads = makeManager();
      await start();
      expect(await target.readAsBytes(), data);
    },
  );

  test(
    'cancel interrupts a server that never returns response headers',
    () async {
      final connected = Completer<void>();
      server.listen((_) => connected.complete());
      final cancelled = expectLater(start(), fails('cancelled'));
      await connected.future.timeout(const Duration(seconds: 5));
      await downloads.cancel(id).timeout(const Duration(seconds: 2));
      await cancelled;
      expect(await target.exists(), isFalse);
    },
  );

  test(
    'a server ignoring Range replaces rather than appends the full body',
    () async {
      await target.parent.create(recursive: true);
      await target.writeAsBytes(prefix);
      server.listen((request) {
        expect(request.headers.value(HttpHeaders.rangeHeader), 'bytes=3-');
        request.response.add(data);
        unawaited(request.response.close());
      });
      await start();
      expect(await target.readAsBytes(), data);
    },
  );

  test('a retired patch requests an explicit full APK fallback, never a silent larger transfer', () async {
    server.listen((request) {
      request.response.statusCode = HttpStatus.gone;
      unawaited(request.response.close());
    });
    await expectLater(
      downloads.download(
        id: id,
        url: Uri.parse('https://127.0.0.1:${server.port}/release.patch'),
        target: target,
        size: data.length,
        headers: const {},
        onProgress: (_, _) {},
      ),
      fails('patchUnavailable'),
    );
    expect(await target.exists(), isFalse);
  });

  test(
    'encoded byte ranges cannot be appended to an unencoded partial APK',
    () async {
      await target.parent.create(recursive: true);
      await target.writeAsBytes(prefix);
      server.listen((request) {
        request.response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
        resume(request);
      });
      await expectLater(start(), fails('verification'));
      expect(await target.exists(), isFalse);
    },
  );

  test('rejects an overlapping range even with the right byte count', () async {
    await target.parent.create(recursive: true);
    await target.writeAsBytes(prefix);
    server.listen((request) {
      request.response.statusCode = HttpStatus.partialContent;
      request.response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes 2-4/6',
      );
      request.response.add([30, 40, 50]);
      unawaited(request.response.close());
    });
    await expectLater(start(), fails('verification'));
    expect(await target.exists(), isFalse);
  });

  for (final chunked in [false, true]) {
    test(
      'rejects oversized ${chunked ? 'chunked' : 'fixed-length'} responses',
      () async {
        server.listen((request) {
          if (!chunked) request.response.contentLength = data.length + 1;
          request.response.add([...data, 70]);
          unawaited(request.response.close());
        });
        await expectLater(start(), fails('verification'));
        expect(await target.exists(), isFalse);
      },
    );
  }

  test(
    'never forwards a bearer token to a redirect, even on the same host',
    () async {
      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        expect(
          request.headers.value(HttpHeaders.authorizationHeader),
          'Bearer private',
        );
        await request.response.redirect(Uri.parse('/other'));
      });
      await expectLater(
        start(headers: {'Authorization': 'Bearer private'}),
        throwsStateError,
      );
      expect(paths, ['/resource']);
      expect(await target.exists(), isFalse);
    },
  );
}
