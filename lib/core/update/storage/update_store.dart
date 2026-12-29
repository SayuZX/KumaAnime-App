import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/manifest.dart';
import '../models/update_state.dart';
import '../verification/update_verifier.dart';

/// All paths are private to the updater. Manifests and data are immutable;
/// only small pointers change at commit. No game saves or account keys here.
class UpdateStore {
  UpdateStore(this.root, this.verifier);
  final Directory root;
  final UpdateVerifier verifier;
  final _verified = <String, UpdateManifest>{};
  final _writers = <String, Future<void>>{};

  File object(String hash) => File('${root.path}/objects/$hash');
  File partial(String hash) => File('${root.path}/partial/$hash.part');
  File get apk => File('${root.path}/apk/nova.apk');
  File _receipt(String digest) => File('${root.path}/manifests/$digest.json');
  File _state(String name) => File('${root.path}/$name.json');

  Future<void> open() async {
    await root.create(recursive: true);
    for (final name in ['objects', 'partial', 'apk', 'manifests']) {
      await Directory('${root.path}/$name').create(recursive: true);
    }
  }

  Future<Map<String, dynamic>> load(String name) async {
    final file = _state(name);
    if (!await file.exists()) return {};
    return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  }

  Future<void> _replace(File output, List<int> bytes) async {
    final next = File('${output.path}.new');
    await next.writeAsBytes(bytes, flush: true);
    await next.rename(output.path);
  }

  Future<void> save(String name, Map<String, dynamic> value) {
    final bytes = utf8.encode(jsonEncode(value));
    final pending = _writers[name] ?? Future<void>.value();
    final next = pending.then((_) => _replace(_state(name), bytes));
    // A disk-full error is reported to the caller, not inherited by future writes.
    _writers[name] = next.onError<FileSystemException>((_, _) {});
    return next;
  }

  Future<void> cache(UpdateManifest manifest) async {
    if (_verified.containsKey(manifest.digest)) return;
    await _replace(_receipt(manifest.digest), manifest.envelope);
    _verified[manifest.digest] = manifest;
  }

  Future<UpdateManifest> receipt(String digest, String channel) async {
    if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(digest))
      throw const UpdateFailure('verification');
    final cached = _verified[digest];
    if (cached != null && cached.channel == channel) return cached;
    final file = _receipt(digest);
    if (!await file.exists() ||
        await file.length() > UpdateVerifier.maxEnvelope)
      throw const UpdateFailure('verification');
    final manifest = await verifier.verify(await file.readAsBytes(), channel);
    if (manifest.digest != digest) throw const UpdateFailure('verification');
    return _verified[digest] = manifest;
  }

  Future<int> usage() async {
    var bytes = 0;
    await for (final entity in root.list(recursive: true, followLinks: false)) {
      if (entity is File) bytes += (await entity.stat()).size;
    }
    return bytes;
  }

  Future<void> prune({
    required Set<String> objects,
    required Set<String> receipts,
    required Set<String> partials,
    bool clear = false,
  }) async {
    final cutoff = DateTime.now().subtract(const Duration(days: 7));
    for (final directory in ['partial', 'objects', 'manifests']) {
      await for (final entry in Directory(
        '${root.path}/$directory',
      ).list(followLinks: false)) {
        if (entry is! File) continue;
        final key = entry.uri.pathSegments.last.split('.').first;
        final live = switch (directory) {
          'objects' => objects.contains(key),
          'manifests' => receipts.contains(key),
          _ => partials.contains(key),
        };
        if (!live && (clear || (await entry.lastModified()).isBefore(cutoff))) {
          await entry.delete();
          if (directory == 'manifests') _verified.remove(key);
        }
      }
    }
  }
}
