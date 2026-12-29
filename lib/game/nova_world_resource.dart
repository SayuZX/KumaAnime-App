import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:path_provider/path_provider.dart';

const _base = String.fromEnvironment('NOVA_CDN_BASE_URL');
const _pin = String.fromEnvironment('NOVA_WORLD_SHA256');
const worldOnDemand = _base != '' && _pin != '';
const _maxPackage = 8 << 20;
const _maxDocument = 16 << 20;

Future<String>? _pending;

Future<String> loadWorldDocument() =>
    _pending ??= _loadWorld().whenComplete(() => _pending = null);

Future<String> _loadWorld() async {
  final directory = await getApplicationSupportDirectory();
  final client = IOClient(
    HttpClient()
      ..autoUncompress = false
      ..connectionTimeout = const Duration(seconds: 15),
  );
  try {
    return await WorldResource(_base, _pin).load(directory, client);
  } finally {
    client.close();
  }
}

final class WorldResource {
  WorldResource(String base, this._digest) {
    final uri = Uri.tryParse(base);
    if (uri == null ||
        uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        !RegExp(r'^[0-9a-f]{64}$').hasMatch(_digest)) {
      throw const FormatException('Invalid Nova World release configuration');
    }
    final prefix = uri.path.replaceFirst(RegExp(r'/+$'), '');
    _url = uri.replace(path: '$prefix/nova-world/$_digest.html.gz');
  }

  final String _digest;
  late final Uri _url;

  Future<String> load(Directory directory, http.Client client) async {
    // One slot across app updates. Never replace the last verified download
    // until the new version has passed both its pin and decode checks.
    final cache = File('${directory.path}/nova-world.html.gz');
    if (await cache.exists()) {
      final page = await _verify(cache, _digest);
      if (page != null) return page;
    }
    final staging = File('${cache.path}.part');
    try {
      await _download(client, staging);
      final page = await _verify(staging, _digest);
      if (page == null) {
        throw const FormatException('Nova World integrity check failed');
      }
      await staging.rename(cache.path);
      return page;
    } finally {
      if (await staging.exists()) await staging.delete();
    }
  }

  Future<void> _download(http.Client client, File file) async {
    final request = http.Request('GET', _url)
      ..followRedirects = false
      ..headers[HttpHeaders.acceptEncodingHeader] = 'identity';
    final response = await client
        .send(request)
        .timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok ||
        (response.contentLength ?? 0) > _maxPackage) {
      await response.stream.listen(null).cancel();
      throw const HttpException('Nova World package unavailable');
    }
    var received = 0;
    final timer = Stopwatch()..start();
    final output = await file.open(mode: FileMode.write);
    try {
      await for (final chunk in response.stream.timeout(
        const Duration(seconds: 20),
      )) {
        if (timer.elapsed > const Duration(minutes: 2)) {
          throw TimeoutException('Nova World download timed out');
        }
        received += chunk.length;
        if (received > _maxPackage) {
          throw const FormatException('Nova World package too large');
        }
        await output.writeFrom(chunk);
      }
    } finally {
      await output.close();
    }
  }
}

// Hash and inflate the same bounded snapshot off the UI isolate. Neither a
// network response nor a previously cached executable is trusted on its own.
Future<String?> _verify(File file, String pin) => Isolate.run(() async {
  final handle = file.openSync();
  final Uint8List bytes;
  try {
    final length = handle.lengthSync();
    if (length == 0 || length > _maxPackage) return null;
    bytes = handle.readSync(length);
  } finally {
    handle.closeSync();
  }
  if (sha256.convert(bytes).toString() != pin) return null;
  var size = 0;
  final document = await gzip.decoder
      .bind(_chunks(bytes))
      .map((chunk) {
        size += chunk.length;
        if (size > _maxDocument) {
          throw const FormatException('Nova World document too large');
        }
        return chunk;
      })
      .transform(utf8.decoder)
      .join();
  if (document.isEmpty) throw const FormatException('Empty Nova World');
  return document;
});

Stream<List<int>> _chunks(Uint8List bytes) async* {
  const step = 4096;
  for (var i = 0; i < bytes.length; i += step) {
    final end = i + step;
    yield Uint8List.sublistView(bytes, i, end < bytes.length ? end : null);
  }
}
