import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/game/nova_world_resource.dart';

void main() {
  test('resource chunks preserve binary bytes without interpreting text', () async {
    final texture = Uint8List(280000);
    for (var i = 0; i < texture.length; ++i) {
      texture[i] = i & 255;
    }
    final hostile = Uint8List.fromList(utf8.encode('</script><script>1</script>'));
    final received = BytesBuilder(copy: false);
    await for (final message in worldResourceMessages(
      installedVersion: (_) => '1.0.261229.01',
      highQuality: true,
      read: (id, path) async => id == 'world.hd' ? texture : hostile,
    )) {
      final data = message['data']! as String;
      expect(data.length, lessThanOrEqualTo(128 * 1024));
      expect(data, isNot(contains('</script>')));
      if (message['path'] == 'world.hd/detail.astc') {
        expect(message['offset'], received.length);
        expect(message['size'], texture.length);
        received.add(base64Decode(data));
      } else {
        expect(base64Decode(data), hostile);
      }
    }
    expect(received.takeBytes(), texture);
  });

  test('standard skips HD; missing optional detail still permits play', () async {
    for (final high in [false, true]) {
      var requestedDetail = false;
      final resources = worldResourceMessages(
        installedVersion: (id) => id == 'world.hd' ? null : '1.0.261229.01',
        highQuality: high,
        read: (id, path) async {
          if (id == 'world.hd') {
            requestedDetail = true;
            return null;
          }
          return Uint8List.fromList([1]);
        },
      );
      final paths = await resources.map((m) => m['path']).toSet();
      expect(paths, contains('world.textures/terrain.astc'));
      expect(paths, isNot(contains('world.hd/detail.astc')));
      expect(requestedDetail, high);
    }
  });

  test('a missing map or oversized resource prevents boot', () async {
    for (final broken in [null, Uint8List(0), Uint8List((4 << 20) + 1)]) {
      final resources = worldResourceMessages(
        installedVersion: (_) => '1.0.261229.01',
        highQuality: false,
        read: (_, path) async => path == 'roads.gz' ? broken : Uint8List(1),
      );
      await expectLater(resources.drain<void>(), throwsFormatException);
    }
  });

  test('a hot-swapped map cannot start a mixed-generation session', () async {
    var version = '1.0.261229.01';
    final resources = worldResourceMessages(
      installedVersion: (id) => id == 'world.maps' ? version : '1.0.261229.01',
      highQuality: false,
      read: (_, path) async {
        if (path == 'roads.gz') version = '1.0.261229.02';
        return Uint8List(1);
      },
    );
    await expectLater(resources.drain<void>(), throwsFormatException);
  });
}
