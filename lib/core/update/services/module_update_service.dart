import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import '../download/download_manager.dart';
import '../models/manifest.dart';
import '../models/update_state.dart';
import '../models/version.dart';
import '../storage/resource_manager.dart';
import '../storage/update_store.dart';
import '../verification/update_verifier.dart';

class AppUpdateService {
  AppUpdateService(this.downloads, this.store, this.version, this.platform);
  final DownloadManager downloads;
  final UpdateStore store;
  final VersionManager version;
  final Map<String, String> platform;

  ModuleRelease? select(UpdateManifest? manifest) {
    if (manifest == null ||
        (platform['packageName'] != null &&
            platform['platform'] == 'android' &&
            platform['packageName'] != 'app.kumaanime'))
      return null;
    ModuleRelease? best;
    for (final item in manifest.applications) {
      if (item.platform != (platform['platform'] ?? Platform.operatingSystem) ||
          item.distribution != platform['distribution'] ||
          (item.architecture != 'universal' &&
              platform['architecture'] != item.architecture))
        continue;
      if (best == null ||
          VersionComparator.compare(item.version, best.version) > 0 ||
          (item.version == best.version && item.architecture != 'universal'))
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
    return installed != null && int.parse(module.buildNumber!) > installed;
  }

  Future<void> launch(ModuleRelease module) async {
    if (!newer(module) || module.distribution != platform['distribution'])
      throw const UpdateFailure('incompatible');
    if (module.distribution == 'apk') {
      if (!await UpdateVerifier.matches(store.apk, module.files.single)) {
        if (await store.apk.exists()) await store.apk.delete();
        throw const UpdateFailure('verification');
      }
      await downloads.installApk(store.apk, module.buildNumber!);
    } else if (!await launchUrl(
      module.storeUrl!,
      mode: LaunchMode.externalApplication,
    )) {
      throw const UpdateFailure('install');
    }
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
