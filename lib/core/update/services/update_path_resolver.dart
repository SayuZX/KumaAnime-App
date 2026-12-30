import 'dart:math' as math;

import '../models/manifest.dart';
import '../models/update_state.dart';
import '../models/version.dart';

final class InstalledPackage {
  InstalledPackage.fromPlatform(Map data)
    : applicationId = data['applicationId'],
      version = data['version'],
      versionCode = data['versionCode'],
      architecture = data['architecture'],
      signerSha256 = data['signerSha256'],
      parts = {
        for (final p in data['parts'])
          p['name'] as String: (p['size'] as int, p['sha256'] as String),
      };
  final String applicationId, version, architecture, signerSha256;
  final int versionCode;
  final Map<String, (int, String)> parts;
}

abstract final class PatchCompatibilityService {
  static const updaterVersion = 1;
  static const algorithm = 'hdiff-sf20';

  static ApkRelease? source(
    DeltaCatalog catalog,
    InstalledPackage installed,
    String channel,
  ) {
    if (channel != catalog.channel ||
        installed.applicationId != catalog.applicationId ||
        installed.architecture != catalog.architecture ||
        installed.signerSha256 != catalog.signerSha256)
      return null;
    final source = catalog.releases[installed.parts['base']?.$2];
    if (source == null ||
        source.updaterVersion == 0 ||
        source.versionCode != installed.versionCode ||
        source.version != installed.version ||
        !source.sameConfiguration(installed.parts.keys))
      return null;
    for (final part in source.parts.values) {
      if (installed.parts[part.path] != (part.size, part.sha256)) return null;
    }
    return source;
  }

  static bool supported(PatchStep step) => step.patches.every(
    (p) => p.algorithm == algorithm && p.minUpdaterVersion <= updaterVersion,
  );
}

/// One immutable plan is used for the quote, queue, resume and installer.
final class UpdatePath {
  UpdatePath(this.module, this.target, [this.steps = const []]);
  final ModuleRelease module;
  final ApkRelease? target;
  final List<PatchStep> steps;
  bool get incremental => steps.isNotEmpty;
  String get base => target?.base ?? module.files.single.sha256;
  int get fullSize => target?.size ?? module.size;
  Iterable<UpdateFile> get artifacts => target?.parts.values ?? module.files;
  late final patches = {
    for (final step in steps)
      for (final patch in step.patches) patch.file.sha256: patch,
  };
  late final files = incremental
      ? [for (final p in patches.values) p.file]
      : artifacts.toList(growable: false);
  late final downloadSize = files.fold<int>(0, (n, f) => n + f.size);
  late final rebuildBytes = steps.fold<int>(
    0,
    (n, step) => n + step.target.size,
  );
  // PackageInstaller stages its own copy. While patching, keep only the last
  // verified intermediate and the set currently under construction.
  late final scratch = incremental
      ? steps.fold<int>(
          fullSize * 2 - downloadSize,
          (peak, step) => math.max(
            peak,
            step.target.size + (step == steps.first ? 0 : step.source.size),
          ),
        )
      : fullSize;
  UpdatePath get full => incremental ? UpdatePath(module, target) : this;
}

abstract final class UpdatePathResolver {
  static const _maxSteps = 4;
  // Budget one byte of transfer per 32 bytes of local reconstruction. This is
  // a selection policy, not a throughput measurement or a promised ETA.
  static int _cost(UpdatePath path) =>
      path.downloadSize * 32 + path.rebuildBytes;

  static UpdatePath resolve(
    ModuleRelease module,
    InstalledPackage? installed, {
    required int? availableBytes,
    required bool split,
    String installedChannel = VersionManager.channel,
    Iterable<String>? installedParts,
    int? installedCode,
    Set<String>? local,
  }) {
    final catalog = module.delta;
    final names = installed?.parts.keys ?? installedParts;
    final code = installed?.versionCode ?? installedCode;
    final target = split
        ? catalog?.releases.values
              .where(
                (r) =>
                    r.split &&
                    r.version == module.version &&
                    names != null &&
                    r.sameConfiguration(names),
              )
              .firstOrNull
        : catalog?.releases[module.files.single.sha256];
    if ((code != null &&
            (target?.versionCode ?? int.parse(module.buildNumber!)) <= code) ||
        (split &&
            (target == null ||
                code == null ||
                (installed != null &&
                    (installed.architecture != catalog!.architecture ||
                        installed.signerSha256 != catalog.signerSha256 ||
                        installed.applicationId != catalog.applicationId))))) {
      throw const UpdateFailure('incompatible');
    }
    final full = UpdatePath(module, target);
    final source = catalog == null || installed == null
        ? null
        : PatchCompatibilityService.source(
            catalog,
            installed,
            installedChannel,
          );
    if (source == null || target == null) {
      if (local != null) throw const UpdateFailure('incompatible');
      return full;
    }
    var paths = {source: UpdatePath(module, source)};
    UpdatePath? best;
    var constrained = false;
    for (var depth = 0; depth < _maxSteps && paths.isNotEmpty; depth++) {
      final next = <ApkRelease, UpdatePath>{};
      for (final step in catalog!.steps) {
        final previous = paths[step.source];
        if (previous == null || !PatchCompatibilityService.supported(step))
          continue;
        if (local != null &&
            !step.patches.every((p) => local.contains(p.file.sha256)))
          continue;
        final path = UpdatePath(module, step.target, [...previous.steps, step]);
        final scratch = step.target == target
            ? path.scratch
            : step.target.size + (previous.incremental ? step.source.size : 0);
        if (availableBytes != null &&
            scratch + (local == null ? path.downloadSize : 0) >
                availableBytes) {
          constrained = true;
          continue;
        }
        if (step.target == target) {
          if (best == null || _cost(path) < _cost(best)) best = path;
        } else {
          final current = next[step.target];
          if (current == null || _cost(path) < _cost(current))
            next[step.target] = path;
        }
      }
      paths = next;
    }
    if (best == null && constrained) {
      if (local != null) throw const UpdateFailure('storage');
      // Quote the patch even on a full disk. Enqueue checks space again,
      // accounting for cached bytes, without substituting an APK.
      return resolve(
        module,
        installed,
        availableBytes: null,
        split: split,
        installedChannel: installedChannel,
      );
    }
    if (local != null && (best == null || best.patches.length != local.length))
      throw const UpdateFailure('incompatible');
    return best ?? full;
  }
}
