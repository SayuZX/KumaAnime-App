import 'dart:io';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/app/desktopStorageMigration.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

String _parent(String root, String kind) =>
    '$root/$kind${Platform.isWindows ? '/com.example' : ''}';
String _old(String root, String kind) =>
    '${_parent(root, kind)}/${Platform.isWindows ? 'Kuma Anime' : 'kumaanime'}';
String _next(String root, String kind) =>
    '${_parent(root, kind)}/${Platform.isWindows ? 'Nova' : 'com.example.kumaanime'}';

class _StoragePaths extends PathProviderPlatform {
  _StoragePaths(this.root);
  final String root;

  Future<String> _directory(String kind) async {
    final directory = Directory(_next(root, kind));
    await directory.create(recursive: true);
    return directory.path;
  }

  @override
  Future<String?> getApplicationSupportPath() => _directory('support');
  @override
  Future<String?> getApplicationCachePath() => _directory('cache');
}

Future<void> _put(String path, List<int> bytes) async {
  final file = File(path);
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes, flush: true);
}

// Each isolate is a fresh app start with independent memoized startup state.
Future<String> _launch(String root) => Isolate.run(() async {
      PathProviderPlatform.instance = _StoragePaths(root);
      await DesktopStorageMigration.initialize();
      return DesktopStorageMigration.resolveStoredPath(
          '${_old(root, 'support')}/emoji/font.ttf');
    });

void main() {
  final desktop = Platform.isWindows || Platform.isLinux;
  late Directory root;
  setUp(() async =>
      root = await Directory.systemTemp.createTemp('nova-migration-test-'));
  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  test(
      'desktop cutover preserves opaque credentials, preferences, caches and stored font paths',
      () async {
    final support = _old(root.path, 'support');
    final cache = _old(root.path, 'cache');
    await _put('$support/flutter_secure_storage.dat', [0, 255, 21, 42]);
    await _put('$support/account.secure', [11, 12, 13]);
    await _put(
        '$support/shared_preferences.json', '{"font":"saved"}'.codeUnits);
    await _put('$support/emoji/font.ttf', [7, 8, 9]);
    await _put('$cache/stickers/one.webp', [3, 2, 1]);

    final resolved = await _launch(root.path);
    expect(
        await File('${_next(root.path, 'support')}/flutter_secure_storage.dat')
            .readAsBytes(),
        [0, 255, 21, 42]);
    expect(
        await File('${_next(root.path, 'support')}/account.secure')
            .readAsBytes(),
        [11, 12, 13]);
    expect(
        await File('${_next(root.path, 'support')}/shared_preferences.json')
            .readAsString(),
        '{"font":"saved"}');
    expect(
        await File('${_next(root.path, 'cache')}/stickers/one.webp')
            .readAsBytes(),
        [3, 2, 1]);
    expect(
      await FileSystemEntity.identical(
        resolved,
        '${_next(root.path, 'support')}/emoji/font.ttf',
      ),
      isTrue,
    );
    expect(await File(resolved).readAsBytes(), [7, 8, 9]);
  }, skip: !desktop);

  test(
      'existing destination records win and a later logout cannot resurrect legacy credentials',
      () async {
    final support = _old(root.path, 'support');
    final destination = _next(root.path, 'support');
    await _put('$support/account.secure', [1, 2]);
    await _put('$support/missing.secure', [7, 8]);
    await _put('$destination/account.secure', [9, 10]);
    await _launch(root.path);
    expect(await File('$destination/account.secure').readAsBytes(), [9, 10]);
    expect(await File('$destination/missing.secure').readAsBytes(), [7, 8]);
    expect(await File('$support/missing.secure').exists(), isTrue);

    await File('$destination/missing.secure').delete();
    await _launch(root.path);
    expect(await File('$destination/missing.secure').exists(), isFalse);
    expect(await File('$destination/account.secure').readAsBytes(), [9, 10]);
  }, skip: !desktop);

  test('a storage type conflict blocks startup and retry preserves the source',
      () async {
    final support = _old(root.path, 'support');
    final destination = _next(root.path, 'support');
    await _put('$support/emoji/font.ttf', [4, 5, 6]);
    await _put('$destination/emoji', [99]);
    await expectLater(_launch(root.path), throwsA(isA<FileSystemException>()));
    expect(await File('$support/emoji/font.ttf').readAsBytes(), [4, 5, 6]);
    await File('$destination/emoji').delete();
    final resolved = await _launch(root.path);
    expect(await File(resolved).readAsBytes(), [4, 5, 6]);
  }, skip: !desktop);
}
