import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/nchat/media/services/once_workspace.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class _PrivateCache extends PathProviderPlatform {
  _PrivateCache(this.path);
  final String path;

  @override
  Future<String?> getApplicationCachePath() async => path;
}

void main() {
  test('a fresh session removes interrupted decryptions but never sweeps an active viewer', () async {
    final cache = await Directory.systemTemp.createTemp('nchat-once-');
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _PrivateCache(cache.path);
    addTearDown(() async {
      PathProviderPlatform.instance = previous;
      await cache.delete(recursive: true);
    });
    final stale = File(
      '${cache.path}/nchat-once/media-old/.crypto-old/payload',
    );
    await stale.parent.create(recursive: true);
    await stale.writeAsString('interrupted');
    final unrelated = await File('${cache.path}/regular').writeAsString('keep');
    final sessions = await Future.wait([
      OnceWorkspace.create(),
      OnceWorkspace.create(),
    ]);
    expect(await stale.exists(), isFalse);
    final open = await File('${sessions.first.path}/presentation')
        .writeAsString('private');
    await OnceWorkspace.initialize();
    await OnceWorkspace.remove(sessions.last);
    expect(await open.readAsString(), 'private');
    await OnceWorkspace.remove(sessions.first);
    expect(await open.exists(), isFalse);
    expect(await unrelated.readAsString(), 'keep');
  });
}
