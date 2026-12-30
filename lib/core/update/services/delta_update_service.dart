import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../download/download_manager.dart';
import '../models/manifest.dart';
import '../models/update_state.dart';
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
  Future<void> verify(File file, DeltaPatch patch) async {
    if (!await UpdateVerifier.matches(file, patch.file)) {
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
    for (final part in path.artifacts) {
      if (!await UpdateVerifier.matches(storage.artifact(part), part))
        throw const UpdateFailure('verification');
    }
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

final class DeltaUpdateService {
  DeltaUpdateService(UpdateStore store, this.downloads, this.platform)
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
  LocalPatchInfo? _preview;

  Future<UpdatePath?> select(
    ModuleRelease? module, {
    Set<String>? local,
  }) async {
    if (module?.distribution != 'apk') return null;
    final catalog = module!.delta;
    InstalledPackage? installed;
    if (catalog != null && independent) {
      try {
        installed = await _reader.read();
      } on PlatformException catch (error) {
        if (error.code != 'incompatible' && error.code != 'verification')
          rethrow;
        return null;
      }
      if (installed.signerSha256 != catalog.signerSha256 ||
          installed.applicationId != catalog.applicationId)
        return null;
    }
    if (split &&
        (installed == null ||
            installed.architecture != catalog!.architecture ||
            !catalog.releases.values.any(
              (set) =>
                  set.split &&
                  set.version == module.version &&
                  set.versionCode > installed!.versionCode &&
                  set.sameConfiguration(installed.parts.keys),
            )))
      return null;
    return UpdatePathResolver.resolve(
      module,
      installed,
      split: split,
      local: local,
      availableBytes: await downloads.availableStorage(),
    );
  }

  /// The Android picker creates a private, unique cache copy. Only that copy
  /// can move into the transfer cache; never move or delete the user's file.
  Future<LocalPatchInfo?> pick(ModuleRelease module) async {
    await discard();
    final selected = await FilePicker.pickFiles();
    if (selected.isEmpty) return null;
    final cache = p.join((await getTemporaryDirectory()).path, 'file_picker');
    final files = <File>[
      for (final item in selected)
        if (item.path != null && p.isWithin(cache, p.normalize(item.path!)))
          File(item.path!),
    ];
    try {
      if (!independent ||
          files.length != selected.length ||
          selected.any((item) => item.extension?.toLowerCase() != 'patch')) {
        throw const UpdateFailure('patch');
      }
      final imported = <String, File>{};
      for (final file in files) {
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
      for (final entry in info._imports.entries) {
        await entry.value.rename(storage.store.partial(entry.key).path);
      }
      return info._path;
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
