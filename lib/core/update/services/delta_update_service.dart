import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../download/download_manager.dart';
import '../models/manifest.dart';
import '../models/update_state.dart';
import '../models/version.dart';
import '../storage/update_store.dart';
import '../verification/update_verifier.dart';
import 'update_path_resolver.dart';

class LocalPatchInfo {
  LocalPatchInfo._(this._path, this._imports);
  final UpdatePath _path;
  final Map<String, File> _imports;
  String get sourceVersion => _path.steps.first.source.version;
  String get targetVersion => _path.module.version;
  String get architecture => _path.module.architecture!;
  String get notes => _path.module.notes;
  int get size => _path.downloadSize;
  int get fullSize => _path.fullSize;
  int get steps => _path.steps.length;
}

final class InstalledPackageReader {
  Future<InstalledPackage>? _installed;
  Future<InstalledPackage> read() =>
      _installed ??= _read().onError((Object error, StackTrace stack) {
        _installed = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<InstalledPackage> _read() async {
    final package = await DownloadManager.platformChannel
        .invokeMapMethod<String, dynamic>('readInstalled');
    if (package == null) throw const UpdateFailure('incompatible');
    return InstalledPackage.fromPlatform(package);
  }
}

final class NativePatchEngine {
  static const _channel = DownloadManager.platformChannel;
  Future<void> cancel() => _channel.invokeMethod<void>('cancelPatch');

  Future<void> apply(
    DeltaPatch patch, {
    required bool installed,
    required bool notifications,
    required void Function(double) onProgress,
  }) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'patchProgress')
        onProgress((call.arguments as num).toDouble());
    });
    try {
      await _channel.invokeMethod<void>('applyPatch', {
        'part': patch.part,
        'sourceInstalled': installed,
        'sourceSha256': patch.source.sha256,
        'sourceSize': patch.source.size,
        'patchSha256': patch.file.sha256,
        'patchSize': patch.file.size,
        'targetSha256': patch.target.sha256,
        'targetSize': patch.target.size,
        'notifications': notifications,
      });
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }
}

final class UpdateStorageManager {
  UpdateStorageManager(this.store);
  final UpdateStore store;
  File staged(String digest) => File('${store.apk.parent.path}/$digest.apk');
  File artifact(UpdateFile part) =>
      part.path == 'base' || part.path == 'nova.apk'
      ? store.apk
      : staged(part.sha256);

  Future<void> removePatches(UpdatePath path) async {
    for (final digest in path.patches.keys) {
      final patch = store.partial(digest);
      if (await patch.exists()) await patch.delete();
    }
  }

  Future<bool> verified(UpdatePath path) async {
    for (final part in path.artifacts) {
      if (!await UpdateVerifier.matches(artifact(part), part)) return false;
    }
    return true;
  }

  Future<void> clear({UpdatePath? keep}) async {
    final paths = {
      if (keep != null)
        for (final f in keep.artifacts) artifact(f).path,
    };
    await for (final entry in store.apk.parent.list(followLinks: false)) {
      if (entry is File && !paths.contains(entry.path)) await entry.delete();
    }
  }
}

final class PatchVerifier {
  PatchVerifier(this.verifier);
  final UpdateVerifier verifier;
  static final _magic = ascii.encode('HDIFFSF20&\x00');

  static Future<bool> hasHeader(File file) async {
    if (!await file.exists() || await file.length() <= _magic.length)
      return false;
    final handle = await file.open();
    try {
      final bytes = await handle.read(_magic.length);
      if (bytes.length != _magic.length) return false;
      for (var i = 0; i < bytes.length; i++) {
        if (bytes[i] != _magic[i]) return false;
      }
      return true;
    } finally {
      await handle.close();
    }
  }

  Future<void> verify(File file, DeltaPatch patch) async {
    if (!await hasHeader(file) ||
        !await UpdateVerifier.matches(file, patch.file)) {
      throw const UpdateFailure('verification');
    }
    await verifier.verifyPatchSignature(patch);
  }
}

/// Partial downloads stay available for a retry. No APK under construction is
/// ever marked ready, including after a process death between native calls.
final class PatchApplier {
  PatchApplier(this.storage);
  final UpdateStorageManager storage;
  final _engine = NativePatchEngine();
  Future<void>? _running;
  Future<void> cancel() async {
    final active = _running;
    if (active == null) return;
    await _engine.cancel();
    await active;
  }

  Future<void> rebuild(
    UpdatePath path, {
    required bool notifications,
    required bool Function() active,
    required void Function(String, double) report,
  }) async {
    if (_running != null) throw const UpdateFailure('incompatible');
    final stopped = Completer<void>();
    _running = stopped.future;
    var completed = 0;
    void check() {
      if (!active()) throw const UpdateFailure('cancelled');
    }

    try {
      await storage.clear();
      for (final step in path.steps) {
        final installed = step == path.steps.first;
        for (final patch in step.patches) {
          check();
          report('applying', completed / path.rebuildBytes);
          await _engine.apply(
            patch,
            installed: installed,
            notifications: notifications,
            onProgress: (value) {
              if (active())
                report(
                  'rebuilding',
                  (completed + value * patch.target.size) / path.rebuildBytes,
                );
            },
          );
          check();
          completed += patch.target.size;
          if (!installed) await storage.staged(patch.source.sha256).delete();
        }
      }
      check();
      report('verifyingApk', 1);
      await storage.staged(path.base).rename(storage.store.apk.path);
      check();
    } finally {
      _running = null;
      stopped.complete();
    }
  }
}

final class PackageInstallerService {
  PackageInstallerService(this.storage, this.downloads);
  final UpdateStorageManager storage;
  final DownloadManager downloads;

  Future<void> install(UpdatePath path) async {
    if (!await storage.verified(path))
      throw const UpdateFailure('verification');
    final free = await downloads.availableStorage();
    if (free != null && free < path.fullSize)
      throw const UpdateFailure('storage');
    await downloads.installApk(
      storage.store.apk,
      path.target?.versionCode.toString() ?? path.module.buildNumber!,
      version: path.module.version,
      parts: [
        for (final f in path.artifacts)
          {
            'name': f.path == 'nova.apk' ? 'base' : f.path,
            'sha256': f.sha256,
            'size': f.size,
          },
      ],
    );
  }
}

final class NovaDeltaUpdateEngine {
  NovaDeltaUpdateEngine(UpdateStore store, this.downloads, this.platform)
    : storage = UpdateStorageManager(store),
      verifier = PatchVerifier(store.verifier);
  final DownloadManager downloads;
  final Map<String, String> platform;
  final UpdateStorageManager storage;
  final PatchVerifier verifier;
  final _reader = InstalledPackageReader();
  late final applier = PatchApplier(storage);
  late final installer = PackageInstallerService(storage, downloads);
  bool get independent =>
      platform['platform'] == 'android' &&
      platform['distribution'] == 'apk' &&
      platform['packageName'] == 'app.kumaanime';
  bool get split => platform['hasSplits'] == 'true';
  bool get supportsPatch =>
      independent &&
      (int.tryParse(platform['updaterVersion'] ?? '') ?? 0) >=
          PatchCompatibilityService.updaterVersion;
  LocalPatchInfo? _preview;

  Future<UpdatePath?> select(
    ModuleRelease? module, {
    Set<String>? local,
  }) async {
    if (module == null || module.distribution != 'apk' || !independent)
      return null;
    final catalog = module.delta;
    final code = int.tryParse(platform['buildNumber'] ?? '');
    final architecture =
        platform['apkArchitecture'] ?? platform['architecture'];
    final signer = platform['signerSha256'];
    final version = platform['version'];
    if (code == null ||
        (version != null &&
            VersionComparator.compare(
                  module.version,
                  VersionManager.fromPackage(
                    version,
                    '$code',
                    display: '',
                  ).displayVersion,
                ) <=
                0) ||
        (catalog != null && signer != catalog.signerSha256) ||
        (module.architecture != 'universal' &&
            module.architecture != architecture &&
            module.architecture != platform['architecture']))
      return null;
    final names = ['base', if (split) ...?platform['splitNames']?.split(':')];
    if (split &&
        (catalog == null ||
            architecture != catalog.architecture ||
            names.length == 1))
      return null;
    InstalledPackage? installed;
    if (supportsPatch &&
        catalog != null &&
        catalog.channel == VersionManager.channel &&
        architecture == catalog.architecture &&
        catalog.steps.any(
          (step) =>
              step.source.versionCode == code &&
              step.source.version == version &&
              step.source.updaterVersion != 0 &&
              step.source.sameConfiguration(names) &&
              PatchCompatibilityService.supported(step),
        )) {
      try {
        installed = await _reader.read();
      } on PlatformException catch (error) {
        if (error.code != 'incompatible' && error.code != 'verification')
          rethrow;
        // Signed package metadata still permits a verified full APK when the
        // installed bytes cannot be read (for example a migrated APK path).
      }
      if (installed != null &&
          (installed.versionCode != code ||
              installed.version != version ||
              installed.signerSha256 != signer ||
              installed.applicationId != catalog.applicationId ||
              installed.architecture != architecture ||
              installed.parts.length != names.length ||
              !names.every(installed.parts.containsKey)))
        return null;
    }
    try {
      return UpdatePathResolver.resolve(
        module,
        installed,
        split: split,
        installedCode: code,
        installedParts: names,
        local: local,
        availableBytes: installed == null
            ? null
            : await downloads.availableStorage(),
      );
    } on UpdateFailure catch (error) {
      if (local != null || error.code != 'incompatible') rethrow;
      return null;
    }
  }

  /// The Android picker creates a private, unique cache copy. Only that copy
  /// can move into the transfer cache; never move or delete the user's file.
  Future<LocalPatchInfo?> pick(ModuleRelease module) async {
    await discard();
    final selected = await FilePicker.pickFiles();
    if (selected.isEmpty) return null;
    final cache = p.join(
      await (await getTemporaryDirectory()).resolveSymbolicLinks(),
      'file_picker',
    );
    final files = <File>[];
    try {
      for (final item in selected) {
        final path = item.path;
        if (path == null) continue;
        final resolved = await File(path).resolveSymbolicLinks();
        if (p.isWithin(cache, resolved)) files.add(File(resolved));
      }
      if (!supportsPatch ||
          files.length != selected.length ||
          selected.any((item) => item.extension?.toLowerCase() != 'patch')) {
        throw const UpdateFailure('patch');
      }
      final imported = <String, File>{};
      for (final file in files) {
        if (!await PatchVerifier.hasHeader(file))
          throw const UpdateFailure('patch');
        final hash = await UpdateVerifier.digest(file);
        if (imported.containsKey(hash)) throw const UpdateFailure('patch');
        imported[hash] = file;
      }
      final path = await select(module, local: imported.keys.toSet());
      if (path == null) throw const UpdateFailure('incompatible');
      for (final patch in path.patches.values) {
        // The picker just indexed these private copies by their actual digest.
        // The queue checks every byte again after the confirmation sheet.
        if (await imported[patch.file.sha256]!.length() != patch.file.size) {
          throw const UpdateFailure('verification');
        }
        await storage.store.verifier.verifyPatchSignature(patch);
      }
      return _preview = LocalPatchInfo._(path, imported);
    } finally {
      if (_preview == null) await _remove(files);
    }
  }

  Future<UpdatePath> confirm(
    LocalPatchInfo info,
    ModuleRelease? current,
  ) async {
    if (!identical(info, _preview)) throw const UpdateFailure('incompatible');
    try {
      if (current != info._path.module)
        throw const UpdateFailure('incompatible');
      final moved = <File>[];
      try {
        for (final entry in info._imports.entries) {
          moved.add(
            await entry.value.rename(storage.store.partial(entry.key).path),
          );
        }
        return info._path;
      } on FileSystemException {
        await _remove(moved);
        rethrow;
      }
    } finally {
      await discard();
    }
  }

  Future<void> discard() async {
    final info = _preview;
    _preview = null;
    if (info != null) await _remove(info._imports.values);
  }

  Future<void> _remove(Iterable<File> files) async {
    for (final file in files) {
      if (await file.exists()) await file.delete();
    }
  }
}
