import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import '../download/download_manager.dart';
import '../models/manifest.dart';
import '../models/update_state.dart';
import '../models/version.dart';
import '../storage/resource_manager.dart';
import '../storage/update_store.dart';
import 'delta_update_service.dart';
import 'update_manifest_service.dart';
import 'update_path_resolver.dart';

class AppUpdateService {
  AppUpdateService(this.downloads, this.store, this.version, this.platform);
  final DownloadManager downloads;
  final UpdateStore store;
  final VersionManager version;
  final Map<String, String> platform;
  late final delta = NovaDeltaUpdateEngine(store, downloads, platform);

  ModuleRelease? select(UpdateManifest? manifest) {
    if (manifest == null ||
        (platform['packageName'] != null &&
            platform['platform'] == 'android' &&
            platform['packageName'] != 'app.kumaanime'))
      return null;
    ModuleRelease? best;
    final installed = platform['apkArchitecture'] ?? platform['architecture'];
    for (final item in manifest.applications) {
      if (item.platform != (platform['platform'] ?? Platform.operatingSystem) ||
          item.distribution != platform['distribution'] ||
          (item.architecture != 'universal' &&
              installed != item.architecture &&
              platform['architecture'] != item.architecture))
        continue;
      if (item.distribution == 'apk' &&
          delta.split &&
          item.architecture != installed)
        continue;
      if (item.distribution == 'apk' &&
          item.delta != null &&
          platform['signerSha256'] != null &&
          platform['signerSha256'] != item.delta!.signerSha256) {
        continue;
      }
      if (best != null) {
        final advances = newer(item), bestAdvances = newer(best);
        if (advances != bestAdvances) {
          if (advances) best = item;
          continue;
        }
        final order = VersionComparator.compare(item.version, best.version);
        if (order < 0 || (order == 0 && item.architecture != installed))
          continue;
      }
      best = item;
    }
    return best;
  }

  bool newer(ModuleRelease module) {
    if (VersionComparator.compare(module.version, version.displayVersion) <= 0)
      return false;
    if (module.platform == 'ios') {
      final current = (platform['buildNumber'] ?? version.platformBuild).split(
        '.',
      );
      final next = module.buildNumber!.split('.');
      if (current.length != 3) return true;
      for (var i = 0; i < 3; i++) {
        final delta = int.parse(next[i]) - int.parse(current[i]);
        if (delta != 0) return delta > 0;
      }
      return false;
    }
    final installed = int.tryParse(
      platform['buildNumber'] ?? version.platformBuild,
    );
    if (installed == null) return false;
    if (module.distribution == 'apk' && delta.split) {
      return module.delta?.releases.values.any(
                (set) =>
                    set.split &&
                    set.version == module.version &&
                    set.versionCode > installed,
              ) ==
              true ||
          int.parse(module.buildNumber!) > installed;
    }
    return int.parse(module.buildNumber!) > installed;
  }

  Future<void> launch(ModuleRelease module, UpdatePath? path) async {
    if (!newer(module) || module.distribution != platform['distribution'])
      throw const UpdateFailure('incompatible');
    if (module.distribution == 'apk') {
      if (path == null || path.module.fingerprint != module.fingerprint)
        throw const UpdateFailure('incompatible');
      await delta.installer.install(path);
    } else {
      await _open(module.storeUrl!);
    }
  }

  Future<void> external() => _open(
    platform['distribution'] == 'play'
        ? Uri.https('play.google.com', '/store/apps/details', {
            'id': platform['packageName'],
          })
        : UpdateManifestService.origin.resolve('/#download'),
  );

  Future<void> _open(Uri uri) async {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication))
      throw const UpdateFailure('install');
  }
}

class ModuleUpdateService {
  const ModuleUpdateService(this.resources);
  final ResourceManager resources;

  /// Expand only the explicit request. A satisfied dependency stays on its
  /// existing version, even when a newer, much larger pack is available.
  List<ModuleRelease> plan(UpdateManifest manifest, Iterable<String> ids) {
    final selected = <String, ModuleRelease>{};
    void visit(String id) {
      if (selected.containsKey(id)) return;
      final module = manifest.resources[id];
      if (module == null || !resources.compatible(module))
        throw const UpdateFailure('incompatible');
      if (resources.installedVersion(id) == module.version) return;
      for (final dep in module.dependencies.entries) {
        final installed = resources.installedVersion(dep.key);
        if (installed == null ||
            VersionComparator.compare(installed, dep.value) < 0)
          visit(dep.key);
      }
      selected[id] = module;
    }

    ids.forEach(visit);
    return selected.values.toList(growable: false);
  }

  int delta(ModuleRelease module) {
    final seen = <String>{};
    var total = 0;
    for (final item in module.files) {
      if (!resources.includes(item) && seen.add(item.sha256))
        total += item.size;
    }
    return total;
  }
}
