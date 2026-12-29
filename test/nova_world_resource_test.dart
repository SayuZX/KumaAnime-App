import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/game/nova_world_resource.dart';

void main() {
  const base = 'https://cdn.example.test/media/';
  const page = '<html>Nova World · perjalanan</html>';
  final package = gzip.encode(utf8.encode(page));
  String digest(List<int> data) => sha256.convert(data).toString();
  final pin = digest(package);
  final world = WorldResource(base, pin);
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('nova-world-');
  });
  tearDown(() async => directory.delete(recursive: true));

  test('the executable requires a pinned HTTPS path', () {
    for (final url in [
      'http://cdn.example.test',
      'https://user@cdn.example.test',
      '$base?query',
      '$base#fragment',
    ]) {
      expect(() => WorldResource(url, pin), throwsFormatException);
    }
    for (final invalid in ['', pin.substring(1), '$pin/other']) {
      expect(() => WorldResource(base, invalid), throwsFormatException);
    }
  });

  test('offline reuse rechecks the cache and replaces tampered bytes', () async {
    var requests = 0;
    final client = MockClient((request) async {
      requests++;
      expect(request.url.toString(), '${base}nova-world/$pin.html.gz');
      expect(request.followRedirects, isFalse);
      expect(request.headers['accept-encoding'], 'identity');
      return http.Response.bytes(package, 200);
    });
    expect(await world.load(directory, client), page);
    expect(await WorldResource(base, pin).load(directory, client), page);
    expect(requests, 1);
    final cache = await directory.list().single as File;
    await cache.writeAsBytes(gzip.encode(utf8.encode('other page')));
    expect(await world.load(directory, client), page);
    expect(requests, 2);
  });

  test('a failed upgrade cannot replace a verified offline copy', () async {
    final client = MockClient((_) async => http.Response.bytes(package, 200));
    expect(await world.load(directory, client), page);
    final upgrade = WorldResource(base, digest(gzip.encode([42])));
    await expectLater(upgrade.load(directory, client), throwsFormatException);
    final offline = MockClient(
      (_) async => throw const SocketException('offline'),
    );
    expect(await world.load(directory, offline), page);
    expect(await directory.list().length, 1);
  });

  test('chunked downloads without a declared size are bounded', () async {
    final chunk = Uint8List(1 << 20);
    final client = MockClient.streaming((_, _) async {
      final stream = Stream<List<int>>.fromIterable(List.filled(9, chunk));
      return http.StreamedResponse(stream, 200);
    });
    await expectLater(world.load(directory, client), throwsFormatException);
    expect(await directory.list().isEmpty, isTrue);
  });

  test('even pinned gzip cannot exceed the decoded limit', () async {
    final oversized = gzip.encode(Uint8List((16 << 20) + 1));
    final client = MockClient((_) async => http.Response.bytes(oversized, 200));
    final resource = WorldResource(base, digest(oversized));
    await expectLater(resource.load(directory, client), throwsFormatException);
    expect(await directory.list().isEmpty, isTrue);
  });
}
