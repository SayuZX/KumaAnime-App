import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show AssetManifest, rootBundle;
import 'package:flutter/widgets.dart' show AppLifecycleState, WidgetsBinding;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/app/version.dart';
import 'package:kumaanime/game/nova_world_resource.dart' show worldPackPaths;
import 'package:path_provider/path_provider.dart';

import '../download/download_manager.dart';
import '../models/manifest.dart';
import '../models/update_state.dart';
import '../models/version.dart';
import '../repositories/update_history_repository.dart';
import '../services/delta_update_service.dart';
import '../services/update_path_resolver.dart';
import '../services/module_update_service.dart';
import '../services/update_manifest_service.dart';
import '../storage/resource_assets.dart';
import '../storage/resource_manager.dart';
import '../storage/update_store.dart';
import '../verification/update_verifier.dart';
import 'update_queue.dart';

class UpdateController extends ChangeNotifier {
  UpdateController({
    DownloadManager? downloads,
    VersionManager? version,
    UpdateManifestService? service,
  }) : _downloads = downloads ?? DownloadManager(),
       _version = version,
       _service = service;
  static final instance = UpdateController();
  final DownloadManager _downloads;
  final _scheduler = UpdateScheduler();
  VersionManager? _version;
  UpdateManifestService? _service;
  UpdateManifest? _manifest;
  ModuleRelease? _app;
  String _installedNotes = '';
  UpdatePath? _path;
  UpdatePath? _pendingInstall;
  bool _installing = false, _importing = false;
  bool get canImportPatch =>
      _ready &&
      _apps.delta.supportsPatch &&
      (_path == null || _path!.incremental) &&
      externalUpdate == null &&
      !_installing &&
      _queue!.prepared == null &&
      !_queue!.jobs.containsKey('core');
  String? get externalUpdate {
    if (!_ready) return null;
    if (_apps.platform['distribution'] == 'play' && _app == null) return 'play';
    if (_apps.delta.independent &&
        ((_app == null &&
                (_apps.delta.split ||
                    _manifest?.applications.any(
                          (a) => a.distribution == 'apk',
                        ) ==
                        true)) ||
            (_app?.distribution == 'apk' &&
                _apps.newer(_app!) &&
                _path == null)))
      return 'website';
    return null;
  }

  bool get hasPreparedApk => _queue?.prepared != null;
  bool get canUseWebsiteInstaller =>
      _ready &&
      !_installing &&
      _apps.delta.independent &&
      !_apps.delta.split &&
      preferences.channel == 'stable' &&
      hasPreparedApk &&
      const {
        'install',
        'installPermission',
        'installInvalid',
      }.contains(_errors['core']);

  Future<void> openExternalUpdate() => _guard(() async {
    if (externalUpdate != null || canUseWebsiteInstaller)
      await _apps.external();
  });
  UpdateQueue? _queue;
  UpdateHistoryRepository? _history;
  ResourceManager? _resources;
  late AppUpdateService _apps;
  late ModuleUpdateService _packs;
  late UpdateNotificationService _notifications;
  StreamSubscription<void>? _changes;
  StreamSubscription<User?>? _account;
  Future<void>? _opening, _checking;
  bool _ready = false, _disposed = false, _notify = false;
  List<ModuleState>? _snapshot;
  final _errors = <String, String>{};
  UpdatePreferences _preferences = const UpdatePreferences();
  UpdatePreferences get preferences => _preferences;
  String get currentVersion =>
      (_version ?? AppVersion.current)?.displayVersion ?? '—';
  String get buildNumber => (_version ?? AppVersion.current)?.build ?? '—';
  ResourceManager get resources => _resources!;
  ResourceManager? get installedResources => _ready ? _resources : null;
  List<UpdateRecord> get history => _history?.records ?? const [];
  UpdateRecord? get whatsNew => _history?.unread;
  DateTime? lastChecked;
  bool get checking => _checking != null;
  bool get checkDue =>
      _ready && !checking && _scheduler.due(preferences, lastChecked);
  String? error;
  int? availableStorage;
  int storageBytes = 0;
  bool internalAllowed = false;
  bool get mandatory =>
      _app?.mandatoryFor(currentVersion) == true && _apps.newer(_app!);
  bool get shouldNotify => _notify && !mandatory && _preferences.notifications;
  bool get worldReady =>
      _ready &&
      worldPackPaths.keys
          .where((id) => id != 'world.hd')
          .every((id) => resources.installedVersion(id) != null);
  ModuleState get core => modules.first;
  int get pendingBytes => modules
      .where(
        (m) =>
            m.installedVersion != null &&
            !m.fullApkOnly &&
            (m.status == UpdateStatus.available ||
                m.status == UpdateStatus.failed),
      )
      .fold(0, (sum, m) => sum + m.downloadSize);

  List<ModuleState> get modules => _snapshot ??= List.unmodifiable([
    _state('core', _app),
    if (_ready)
      for (final id in {...?_manifest?.resources.keys, ...resources.installed})
        _state(id, _manifest?.resources[id]),
  ]);

  ModuleState _state(String id, ModuleRelease? latest) {
    final app = id == 'core';
    final stored = app ? null : resources.release(id);
    final installed = app ? currentVersion : stored?.version;
    final bundled = app && preferences.channel == VersionManager.channel
        ? _installedNotes
        : '';
    // A manually installed build may be newer than the cached catalog.
    if (bundled.isNotEmpty &&
        latest != null &&
        VersionComparator.compare(latest.version, currentVersion) < 0) {
      latest = null;
    }
    final entry = latest ?? stored;
    final queue = _queue;
    final job = queue?.jobs[id];
    final fault = _errors[id] ?? job?.error;
    final path = app ? job?.path ?? queue?.prepared ?? _path : null;
    var status = UpdateStatus.current;
    if (latest != null) {
      if (app && _apps.newer(latest)) {
        status = latest.distribution == 'apk' && queue?.prepared != null
            ? UpdateStatus.restartRequired
            : UpdateStatus.available;
      } else if (!app && !resources.compatible(latest)) {
        status = UpdateStatus.incompatible;
      } else if (!app && installed != latest.version) {
        status = UpdateStatus.available;
      }
    }
    if (app && _installing) {
      status = UpdateStatus.installing;
    } else if (job != null) {
      status = job.status;
    } else if (fault != null) {
      status = fault == 'incompatible'
          ? UpdateStatus.incompatible
          : UpdateStatus.failed;
    } else if (status == UpdateStatus.current &&
        queue?.completed.contains(id) == true) {
      status = UpdateStatus.success;
    }
    return ModuleState(
      id: id,
      installedVersion: installed,
      latestVersion: entry?.version,
      apkArchitecture: app && _ready && _apps.delta.independent
          ? _apps.platform['apkArchitecture']
          : null,
      androidVersionCode: app && _ready && _apps.delta.independent
          ? _apps.platform['buildNumber']
          : null,
      minAppVersion: entry?.minAppVersion,
      maxAppVersion: entry?.maxAppVersion,
      notes: entry == null || (entry.version == installed && entry.notes.isEmpty)
          ? bundled
          : entry.notes,
      required: entry?.required ?? false,
      releaseDate: entry?.releaseDate,
      mandatoryReason: entry?.mandatoryReason,
      installedSize: stored?.size ?? 0,
      downloadSize: latest == null
          ? 0
          : app
          ? path?.downloadSize ?? (externalUpdate == null ? latest.size : 0)
          : _packs.delta(latest),
      fullSize: path?.fullSize ?? 0,
      patchCount: path?.steps.length ?? 0,
      patchStage: job?.stage,
      bytesPerSecond: job?.rate ?? 0,
      remaining: job?.eta,
      progress: job?.progress ?? 0,
      status: status,
      error: fault,
      canRollback: !app && resources.canRollback(id),
      checksums: path == null
          ? entry?.checksums ?? const {}
          : {
              for (final part in path.artifacts)
                (part.path == 'base' ? 'nova.apk' : part.path): part.sha256,
              for (final patch in path.patches.values)
                patch.file.path: patch.file.sha256,
            },
      dependencies: entry?.dependencies ?? const {},
    );
  }

  void _changed() {
    _snapshot = null;
    if (!_disposed) notifyListeners();
  }

  Future<void> _guard(Future<void> Function() action, {String? id}) async {
    try {
      await action();
    } on Object catch (failure, stack) {
      error = updateError(failure);
      if (id != null) _errors[id] = error!;
      if (failure is Error)
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: failure,
            stack: stack,
            library: 'Nova updates',
          ),
        );
      _changed();
    }
  }

  Future<void> initialize() {
    if (_ready) return Future.value();
    return _opening ??= _guard(_open).whenComplete(() => _opening = null);
  }

  Future<void> _open() async {
    if (_version == null && AppVersion.current == null) await AppVersion.init();
    _version ??= AppVersion.current!;
    final platform = await _downloads.platformInfo();
    if (platform['platform'] == 'android' &&
        platform['version'] != null &&
        platform['buildNumber'] != null) {
      _version = VersionManager.fromPackage(
        platform['version']!,
        platform['buildNumber']!,
        display: '',
      );
    }
    VersionComparator.order(currentVersion);
    _service ??= UpdateManifestService(
      UpdateStore(
        Directory(
          '${(await getApplicationSupportDirectory()).path}/nova-updates',
        ),
        UpdateVerifier(
          origin: UpdateManifestService.origin,
          internalOrigin: UpdateManifestService.internalOrigin,
        ),
      ),
    );
    final service = _service!;
    final store = service.store;
    await store.open();
    await service.open();
    final settings = await store.load('preferences');
    _preferences = settings.isEmpty
        ? UpdatePreferences(
            channel: currentUserSettings?.receivePreReleases == true
                ? 'beta'
                : 'stable',
          )
        : UpdatePreferences.fromJson(settings);
    internalAllowed = await service.internalAllowed;
    if (!updateChannels.contains(_preferences.channel) ||
        (!internalAllowed && _preferences.channel == 'internal')) {
      _preferences = _preferences.copyWith(channel: 'stable');
    }
    await _downloads.initialize();
    await _configure();
    _notifications = UpdateNotificationService(store);
    await _notifications.open();
    _apps = AppUpdateService(_downloads, store, _version!, platform);
    _resources = ResourceManager(store, currentVersion);
    await resources.open(internalAllowed: internalAllowed);
    _packs = ModuleUpdateService(resources);
    await _cached();
    final installResult = _apps.delta.independent && Platform.isAndroid
        ? await DownloadManager.platformChannel.invokeMethod<String>(
            'installResult',
          )
        : null;
    final day = currentVersion.substring(0, currentVersion.lastIndexOf('.'));
    final assets = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final version in [currentVersion, day]) {
      final asset = 'assets/release_notes/${VersionManager.channel}/$version.txt';
      if (assets.getAssetVariants(asset) == null) continue;
      _installedNotes = (await rootBundle.loadString(asset)).trim();
      break;
    }
    _history = UpdateHistoryRepository(store);
    await _history!.open(
      currentVersion,
      _app?.version == currentVersion && _app!.notes.isNotEmpty
          ? _app!.notes
          : _installedNotes,
      installError: installResult,
    );
    _queue = UpdateQueue(
      _downloads,
      service,
      resources,
      _history!,
      _changed,
      _apps.delta,
      (path) {
        _pendingInstall = path;
        unawaited(_installWhenVisible());
      },
    );
    await _queue!.restore(_manifest, _path, preferences);
    if (_history!.unread?.id == 'core' &&
        _history!.unread?.version == currentVersion) {
      _queue!.completed.add('core');
    }
    if (installResult != null) {
      if (_path == null) {
        error = installResult;
      } else {
        _errors['core'] = installResult;
      }
    }
    await _queue!.prune();
    _ready = true;
    if (identical(this, instance)) ResourceScope.current.value = resources;
    resources.addListener(_activated);
    _changes = _downloads.changes.listen((_) => unawaited(_guard(_resume)));
    if (FirebaseBootstrap.initialized) {
      _account = FirebaseAuth.instance.idTokenChanges().listen(
        (_) => unawaited(_guard(_refreshAuthorization)),
      );
    }
    _changed();
  }

  Future<void> _cached() async {
    _manifest = null;
    try {
      _manifest = await _service!.cached(preferences.channel);
    } on UpdateFailure catch (failure) {
      error = failure.code;
    }
    _app = _apps.select(_manifest);
    _path = await _resolve(_app);
    final checks = await _service!.store.load('checks');
    lastChecked = _manifest == null
        ? null
        : DateTime.tryParse(checks[preferences.channel] ?? '');
  }

  Future<UpdatePath?> _resolve(ModuleRelease? app) async {
    if (app == null || !_apps.newer(app)) return null;
    return _apps.delta.select(app);
  }

  Future<void> _refreshAuthorization() async {
    internalAllowed = await _service!.internalAllowed;
    resources.allowInternal(internalAllowed);
    if (!internalAllowed && preferences.channel == 'internal') {
      await savePreferences(preferences.copyWith(channel: 'stable'));
    }
    _changed();
  }

  Future<void> _resume() async {
    await _queue!.reconsider(preferences);
    await _installWhenVisible();
  }

  Future<void> _installWhenVisible() async {
    final path = _pendingInstall;
    if (path == null || _disposed || _installing) return;
    if (!identical(_queue!.prepared, path)) {
      _pendingInstall = null;
      return;
    }
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _pendingInstall = null;
    await _guard(() => _launch(path.module), id: 'core');
  }

  void _activated() {
    _changed();
    unawaited(refreshStorage());
  }

  Future<void> _configure() => _downloads.configure(
    wifiOnly: preferences.wifiOnly || !preferences.mobileData,
    chargingOnly: preferences.chargingOnly,
    background: preferences.background,
    notifications: preferences.notifications,
  );

  Future<void> check({bool automatic = false}) async {
    await initialize();
    if (!_ready) return;
    if (_checking != null) return _checking!;
    if (automatic && !_scheduler.due(preferences, lastChecked)) {
      _notify = false;
      return;
    }
    final pending = _checking = _guard(() => _check(automatic));
    _changed();
    try {
      await pending;
    } finally {
      _checking = null;
      _changed();
    }
  }

  Future<void> _check(bool automatic) async {
    error = null;
    _errors.clear();
    _notify = false;
    final service = _service!;
    final channel = preferences.channel;
    final manifest = await service.fetch(channel);
    if (preferences.channel != channel || _disposed) return;
    final app = _apps.select(manifest);
    final path = await _resolve(app);
    if (preferences.channel != channel || _disposed) return;
    if (_manifest?.digest != manifest.digest)
      await _queue!.reconcile(manifest, app);
    _manifest = manifest;
    _app = app;
    _path = path;
    final now = DateTime.now().toUtc();
    final checks = await service.store.load('checks');
    await service.store.save('checks', {
      ...checks,
      channel: now.toIso8601String(),
    });
    lastChecked = now;
    if (_queue!.prepared != null &&
        (_queue!.prepared!.base != path?.base ||
            _queue!.prepared!.module.fingerprint != app?.fingerprint)) {
      await _queue!.discardApk();
    }
    _changed();
    if (automatic &&
        _app != null &&
        _apps.newer(_app!) &&
        !mandatory &&
        preferences.notifications &&
        _notifications.eligible(_app!.version)) {
      _notify = true;
      await _notifications.snooze(
        _app!.version,
        delay: UpdateScheduler.interval,
      );
    }
    for (final id in _scheduler.automatic(preferences, modules)) {
      await update(id);
    }
  }

  Future<void> _action(String id, Future<void> Function() action) =>
      _guard(() async {
        await initialize();
        if (!_ready) return;
        error = null;
        _errors.remove(id);
        await action();
        _changed();
      }, id: id);

  Future<void> update(String id) => _action(id, () async {
    final manifest = _manifest;
    if (manifest == null) throw const UpdateFailure('manifest');
    if (id == 'core' && (_installing || _importing)) return;
    if (id == 'core' && _queue!.jobs[id]?.active == true) return;
    if (id == 'core' && externalUpdate != null) return _apps.external();
    if (_queue!.jobs[id] case final job?) {
      if (id == 'core' && job.path?.incremental != true) {
        throw const UpdateFailure('patch');
      }
      if (job.local &&
          job.status == UpdateStatus.failed &&
          job.error == 'verification') {
        await _queue!.cancel(id);
        throw const UpdateFailure('patch');
      }
      return _queue!.resume(id);
    }
    if (id != 'core')
      return _queue!.enqueue(manifest, _packs.plan(manifest, [id]), id);
    final app = _app;
    if (app == null || !_apps.newer(app))
      throw const UpdateFailure('incompatible');
    _notify = false;
    if (app.distribution != 'apk' || _queue!.prepared != null) {
      await _launch(app);
      return;
    }
    final path = _path;
    if (path == null || !path.incremental) throw const UpdateFailure('patch');
    await _service!.headers(manifest.channel);
    if (_disposed || manifest != _manifest || _queue!.jobs.containsKey(id)) {
      return;
    }
    await _queue!.enqueue(manifest, [app], id, path: path);
  });

  Future<void> _launch(ModuleRelease app) async {
    if (_installing || _disposed || _app?.fingerprint != app.fingerprint)
      return;
    final prepared = _queue!.prepared;
    _pendingInstall = null;
    _installing = app.distribution == 'apk';
    _changed();
    try {
      await _service!.headers(preferences.channel);
      if (_disposed || !identical(prepared, _queue!.prepared)) return;
      await _apps.launch(app, prepared);
    } on Object catch (failure) {
      if (updateError(failure) == 'verification') await _queue!.discardApk();
      rethrow;
    } finally {
      _installing = false;
      _changed();
    }
  }

  Future<void> _restart({required bool full}) => _action('core', () async {
    final path = _queue!.jobs['core']?.path ?? _queue!.prepared ?? _path;
    final manifest = _manifest;
    if (_installing ||
        _importing ||
        path == null ||
        manifest == null ||
        (!full && !path.incremental)) {
      throw const UpdateFailure('incompatible');
    }
    await _service!.headers(manifest.channel);
    if (manifest != _manifest || _installing || _disposed) return;
    _pendingInstall = null;
    _notify = false;
    await _queue!.cancel('core');
    if (manifest != _manifest) throw const UpdateFailure('manifest');
    await _queue!.enqueue(
      manifest,
      [path.module],
      'core',
      path: full ? path.full : path,
    );
  });

  Future<void> downloadFullApk() => _restart(full: true);
  Future<void> redownloadPatch() => _restart(full: false);

  Future<LocalPatchInfo?> pickLocalPatch() async {
    if (_importing || !canImportPatch || _installing) return null;
    LocalPatchInfo? info;
    _importing = true;
    try {
      if (_path == null) await check();
      await _guard(() async {
        final app = _app;
        if (!canImportPatch ||
            app == null ||
            app.distribution != 'apk' ||
            _path == null) {
          throw const UpdateFailure('incompatible');
        }
        error = null;
        await _service!.headers(preferences.channel);
        info = await _apps.delta.pick(app);
      });
      return info;
    } finally {
      _importing = false;
      _changed();
    }
  }

  Future<void> discardLocalPatch() => _guard(_apps.delta.discard);

  Future<void> installLocalPatch(LocalPatchInfo info) =>
      _action('core', () async {
        final manifest = _manifest;
        if (!canImportPatch || manifest == null) {
          await _apps.delta.discard();
          throw const UpdateFailure('incompatible');
        }
        final ready = Completer<bool>();
        _importing = true;
        final UpdatePath path;
        try {
          path = await _apps.delta.confirm(info, _app);
          try {
            if (manifest != _manifest) throw const UpdateFailure('manifest');
            await _queue!.enqueue(
              manifest,
              [path.module],
              'core',
              path: path,
              local: ready,
            );
          } on Object {
            if (!_queue!.jobs.containsKey('core'))
              await _apps.delta.storage.removePatches(path);
            rethrow;
          }
        } finally {
          _importing = false;
        }
        if (await ready.future &&
            identical(_queue!.prepared, path) &&
            !_disposed) {
          _pendingInstall = path;
          await _installWhenVisible();
        }
      });

  Future<void> updateAll() async {
    for (final item in modules) {
      if (item.fullApkOnly || (item.id == 'core' && externalUpdate != null)) {
        continue;
      }
      if (item.installedVersion != null &&
          (item.status == UpdateStatus.available ||
              item.status == UpdateStatus.failed ||
              item.status == UpdateStatus.restartRequired))
        await update(item.id);
    }
  }

  Future<void> installWorld() => _action('world', () async {
    final manifest = _manifest;
    if (manifest == null) throw const UpdateFailure('manifest');
    final ids = worldPackPaths.keys.where(
      (id) =>
          id != 'world.hd' ||
          (preferences.quality == 'high' && manifest.resources.containsKey(id)),
    );
    final plan = _packs.plan(manifest, ids);
    for (final module in plan) {
      _errors.remove(module.id);
    }
    await _queue!.enqueue(manifest, plan, 'world');
  });

  Future<void> pause(String id) => _action(id, () => _queue!.pause(id));
  Future<void> resume(String id) => _action(id, () => _queue!.resume(id));
  Future<void> cancel(String id) => _action(id, () async {
    if (id == 'core') {
      if (_installing) return;
      _pendingInstall = null;
    }
    await _queue!.cancel(id);
  });
  Future<void> rollback(String id) => _action(
    id,
    () => _queue!.serial(() async {
      if (_queue!.jobs.isNotEmpty) throw const UpdateFailure('incompatible');
      await ResourceRollbackService(resources).restore(id);
      _queue!.completed.remove(id);
      await _history!.add(
        id,
        resources.installedVersion(id)!,
        resources.release(id)!.notes,
        status: UpdateStatus.current,
      );
    }),
  );
  Future<void> remove(String id) => _action(id, () async {
    if (_queue!.jobs.isNotEmpty) throw const UpdateFailure('incompatible');
    await _queue!.serial(() => resources.remove(id));
    await _queue!.prune(clear: true);
    await refreshStorage();
  });

  Future<void> refreshStorage() => _guard(() async {
    if (!_ready) return;
    availableStorage = await _downloads.availableStorage();
    storageBytes = await _service!.store.usage();
    _changed();
  });

  Future<void> clearCache() => _guard(() async {
    if (!_ready ||
        _installing ||
        _importing ||
        _queue!.jobs.values.any((job) => job.module.id != 'core' || job.active))
      throw const UpdateFailure('incompatible');
    await _queue!.cancel('core');
    _errors.remove('core');
    await _queue!.prune(clear: true, discardPackage: true);
    await refreshStorage();
  });

  Future<void> savePreferences(UpdatePreferences value) => _guard(() async {
    await initialize();
    if (!_ready) return;
    final changedChannel = preferences.channel != value.channel;
    if (mandatory &&
        changedChannel &&
        !(preferences.channel == 'internal' && !internalAllowed)) {
      throw const UpdateFailure('incompatible');
    }
    if (!updateChannels.contains(value.channel) ||
        (value.channel == 'internal' && !await _service!.internalAllowed)) {
      throw const UpdateFailure('unauthorized');
    }
    if (changedChannel) {
      if (_installing) throw const UpdateFailure('incompatible');
      await _apps.delta.discard();
      for (final id in _queue!.jobs.keys.toList()) {
        await _queue!.cancel(id);
      }
      await _queue!.discardApk();
      _manifest = null;
      _app = null;
      _path = null;
      _queue!.completed.clear();
      _notify = false;
    }
    _preferences = value;
    await _service!.store.save('preferences', value.toJson());
    await _configure();
    await _queue!.reconsider(value);
    if (changedChannel) {
      await _cached();
      _changed();
      await _checking;
      await check();
    }
    _changed();
  });

  Future<void> remindLater() => _guard(() async {
    _notify = false;
    if (_app != null) await _notifications.snooze(_app!.version);
    _changed();
  });

  Future<void> markWhatsNewRead() => _guard(() async {
    _history!.unread = null;
    await _history!.save();
    _changed();
  });

  @override
  void dispose() {
    _disposed = true;
    _changes?.cancel();
    _account?.cancel();
    _queue?.stop();
    if (_ready) unawaited(_apps.delta.discard());
    if (identical(this, instance)) ResourceScope.current.value = null;
    _resources?.dispose();
    _service?.close();
    super.dispose();
  }
}
