import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/game/nova_world_resource.dart' show worldPackPaths;

import '../models/manifest.dart';
import '../models/update_state.dart';
import '../models/version.dart';
import '../verification/update_verifier.dart';
import 'update_store.dart';

class _Installation {
  _Installation(this.manifest, this.release);
  final UpdateManifest manifest;
  final ModuleRelease release;
  Map<String, String> toJson() => {
    'channel': manifest.channel,
    'digest': manifest.digest,
  };
}

/// The activation unit is a map of signed receipts, not a mutable directory.
/// A crash before the pointer rename leaves the entire old generation active.
class ResourceManager extends ChangeNotifier {
  ResourceManager(this.store, this.currentVersion);
  final UpdateStore store;
  final String currentVersion;
  final _verifiedObjects = <String>{};
  Map<String, _Installation> _active = {}, _previous = {};
  Map<String, String> _highest = {}, _fingerprints = {};
  bool _internal = false;
  Map<String, Map<String, String>> _labels = const {};
  Map<String, Map<String, String>> get labels =>
      release('localization') == null ? const {} : _labels;

  Future<Map<String, Map<String, String>>> _translations(
    _Installation? entry,
  ) async {
    if (entry == null) return const {};
    final result = <String, Map<String, String>>{};
    for (final file in entry.release.files) {
      if (!RegExp(r'^[a-z]{2}\.json$').hasMatch(file.path)) continue;
      if (file.size > 256 << 10) throw const UpdateFailure('verification');
      final data = jsonDecode(await store.object(file.sha256).readAsString());
      if (data is! Map ||
          data.values.any(
            (v) => v is! String || v.trim().isEmpty || v.length > 100,
          )) {
        throw const UpdateFailure('verification');
      }
      result[file.path.substring(0, 2)] = Map<String, String>.unmodifiable(
        data,
      );
    }
    return Map.unmodifiable(result);
  }

  void allowInternal(bool enabled) {
    if (_internal == enabled) return;
    _internal = enabled;
    notifyListeners();
  }

  Iterable<String> get installed =>
      _active.keys.where((id) => release(id) != null);
  ModuleRelease? release(String id) {
    final active = _active[id];
    if (active == null ||
        (!_internal && active.manifest.channel == 'internal') ||
        !active.release.supports(currentVersion))
      return null;
    for (final dependency in active.release.dependencies.keys) {
      final pack = _active[dependency];
      if (pack == null ||
          (!_internal && pack.manifest.channel == 'internal') ||
          !pack.release.supports(currentVersion))
        return null;
    }
    return active.release;
  }

  String? installedVersion(String id) => release(id)?.version;
  bool canRollback(String id) =>
      _previous.containsKey(id) &&
      (_internal || _previous[id]!.manifest.channel != 'internal');
  bool includes(UpdateFile file) => _verifiedObjects.contains(file.sha256);
  Future<bool> stage(UpdateFile item, File partial) async {
    if (!await UpdateVerifier.matches(partial, item)) return false;
    await partial.rename(store.object(item.sha256).path);
    _verifiedObjects.add(item.sha256);
    return true;
  }

  Set<String> get receipts => {
    for (final entry in [..._active.values, ..._previous.values])
      entry.manifest.digest,
  };
  Set<String> get hashes => {
    for (final entry in [..._active.values, ..._previous.values])
      for (final item in entry.release.files) item.sha256,
  };

  Future<Map<String, _Installation>> _restore(Map? values) async {
    final result = <String, _Installation>{};
    if (values == null) return result;
    for (final key in values.keys) {
      final row = values[key];
      try {
        final manifest = await store.receipt(row['digest'], row['channel']);
        final entry = manifest.resources[key];
        if (entry != null) result[key] = _Installation(manifest, entry);
      } on UpdateFailure {
        // A missing/corrupt receipt cannot turn cached bytes into trusted data.
        continue;
      }
    }
    return result;
  }

  Future<void> open({required bool internalAllowed}) async {
    _internal = internalAllowed;
    final state = await store.load('installed');
    _highest = Map.from(state['highest'] ?? {});
    _fingerprints = Map.from(state['fingerprints'] ?? {});
    _verifiedObjects.clear();
    _active = await _restore(state['active']);
    _previous = await _restore(state['previous']);
    final bad = <String>{};
    for (final id in (state['active'] as Map? ?? {}).keys.cast<String>()) {
      final entry = _active[id]?.release;
      if (entry == null || !await _verify(entry)) bad.add(id);
    }
    if (bad.isNotEmpty) {
      for (final id in bad) {
        _active.remove(id);
        final previous = _previous.remove(id);
        if (previous != null && await _verify(previous.release))
          _active[id] = previous;
      }
      // A dependency may have fallen back. Restore dependents from their own
      // signed previous generation instead of discarding a working World.
      for (final id in _active.keys.toList()) {
        if (_dependenciesMet(_active[id]!.release, _active)) continue;
        final previous = _previous.remove(id);
        if (previous != null && await _verify(previous.release))
          _active[id] = previous;
      }
      _dropBrokenDependencies(_active);
      await _commit(_active, _previous);
    } else {
      _labels = await _translations(_active['localization']);
      notifyListeners();
    }
  }

  static void _dropBrokenDependencies(Map<String, _Installation> installed) {
    int before;
    do {
      before = installed.length;
      installed.removeWhere(
        (_, entry) => !_dependenciesMet(entry.release, installed),
      );
    } while (before != installed.length);
  }

  static bool _dependenciesMet(
    ModuleRelease module,
    Map<String, _Installation> installed,
  ) => module.dependencies.entries.every((dep) {
    final candidate = installed[dep.key];
    return candidate != null &&
        VersionComparator.compare(candidate.release.version, dep.value) >= 0;
  });

  Future<bool> verifyObject(UpdateFile item) async {
    if (includes(item)) return true;
    if (!await UpdateVerifier.matches(store.object(item.sha256), item))
      return false;
    _verifiedObjects.add(item.sha256);
    return true;
  }

  Future<bool> _verify(ModuleRelease entry) async {
    for (final item in entry.files) {
      if (!await verifyObject(item)) return false;
    }
    return true;
  }

  bool compatible(ModuleRelease entry) {
    if (!entry.supports(currentVersion)) return false;
    final high = _highest[entry.id];
    if (high != null &&
        (VersionComparator.compare(entry.version, high) < 0 ||
            (entry.version == high &&
                _fingerprints[entry.id] != entry.fingerprint)))
      return false;
    final paths = worldPackPaths[entry.id];
    if (paths != null &&
        (!paths.every(entry.checksums.containsKey) ||
            entry.files.any((file) => file.size > 4 << 20)))
      return false;
    return true;
  }

  Future<void> activate(UpdateManifest manifest, Iterable<String> ids) async {
    if (manifest.channel == 'internal' && !_internal)
      throw const UpdateFailure('unauthorized');
    final next = {..._active}, backup = {..._previous};
    final high = {..._highest}, fingerprints = {..._fingerprints};
    for (final id in ids) {
      final module = manifest.resources[id];
      if (module == null || !compatible(module))
        throw const UpdateFailure('incompatible');
      if (!await _verify(module)) throw const UpdateFailure('verification');
      final old = _active[id];
      if (old != null && old.release.fingerprint != module.fingerprint)
        backup[id] = old;
      high[id] = module.version;
      fingerprints[id] = module.fingerprint;
      next[id] = _Installation(manifest, module);
    }
    if (!next.values.every((item) => _dependenciesMet(item.release, next)))
      throw const UpdateFailure('incompatible');
    await _commit(next, backup, high: high, fingerprints: fingerprints);
  }

  Future<void> _commit(
    Map<String, _Installation> next,
    Map<String, _Installation> backup, {
    Map<String, String>? high,
    Map<String, String>? fingerprints,
  }) async {
    final translations =
        identical(next['localization'], _active['localization']) &&
            _labels.isNotEmpty
        ? _labels
        : await _translations(next['localization']);
    await store.save('installed', {
      'active': next,
      'previous': backup,
      'highest': high ?? _highest,
      'fingerprints': fingerprints ?? _fingerprints,
    });
    _labels = translations;
    _active = next;
    _previous = backup;
    _highest = high ?? _highest;
    _fingerprints = fingerprints ?? _fingerprints;
    notifyListeners();
  }

  Future<void> remove(String id) async {
    final next = {..._active}..remove(id);
    _dropBrokenDependencies(next);
    final backup = {..._previous}
      ..removeWhere((key, _) => !next.containsKey(key));
    await _commit(next, backup);
  }

  UpdateFile? _entry(String id, String path) {
    final items = release(id)?.files;
    if (items == null) return null;
    for (final file in items) {
      if (file.path == path && includes(file)) return file;
    }
    return null;
  }

  File? file(String id, String path) {
    final item = _entry(id, path);
    return item == null ? null : store.object(item.sha256);
  }

  Future<Uint8List?> tryRead(String id, String path) async {
    final item = _entry(id, path);
    if (item == null) return null;
    final object = store.object(item.sha256);
    if (await object.exists() && await object.length() == item.size) {
      final bytes = await object.readAsBytes();
      if (sha256.convert(bytes).toString() == item.sha256) return bytes;
    }
    _verifiedObjects.remove(item.sha256);
    if (canRollback(id)) {
      await ResourceRollbackService(this).restore(id);
      return tryRead(id, path);
    }
    await remove(id);
    throw const UpdateFailure('verification');
  }

  Future<Uint8List> read(String id, String path) async =>
      await tryRead(id, path) ?? (throw const UpdateFailure('verification'));

  void forgetPruned(Set<String> keep) => _verifiedObjects.retainAll(keep);
}

class ResourceRollbackService {
  const ResourceRollbackService(this.manager);
  final ResourceManager manager;

  Future<void> restore(String id) async {
    final next = {...manager._active}, backup = {...manager._previous};
    final pending = <String>{id};
    while (pending.isNotEmpty) {
      final key = pending.first;
      pending.remove(key);
      final previous = backup.remove(key);
      if (previous == null ||
          !manager.canRollback(key) ||
          !previous.release.supports(manager.currentVersion)) {
        throw const UpdateFailure('incompatible');
      }
      for (final item in previous.release.files) {
        if (!await UpdateVerifier.matches(
          manager.store.object(item.sha256),
          item,
        ))
          throw const UpdateFailure('verification');
        manager._verifiedObjects.add(item.sha256);
      }
      next[key] = previous;
      for (final entry in next.values) {
        if (!ResourceManager._dependenciesMet(entry.release, next))
          pending.add(entry.release.id);
      }
    }
    // Keep the high-water mark: only this explicitly retained generation may roll back.
    await manager._commit(next, backup);
  }
}
