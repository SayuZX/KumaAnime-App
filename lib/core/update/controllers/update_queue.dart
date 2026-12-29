import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import '../download/download_manager.dart';
import '../models/manifest.dart';
import '../models/update_state.dart';
import '../repositories/update_history_repository.dart';
import '../services/update_manifest_service.dart';
import '../storage/resource_manager.dart';
import '../storage/update_store.dart';
import '../verification/update_verifier.dart';

String updateError(Object error) => switch (error) {
  UpdateFailure(:final code) => code,
  FileSystemException() => 'storage',
  SocketException() ||
  TimeoutException() ||
  http.ClientException() => 'offline',
  FormatException() => 'verification',
  PlatformException() => 'install',
  _ => 'download',
};

class Transfer {
  Transfer(this.module, this.group);
  final ModuleRelease module;
  String group;
  UpdateStatus status = UpdateStatus.queued;
  String? error, runningHash;
  double rate = 0;
  int completed = 0, received = 0, bytes = 0;
  bool active = false, ready = false;
  bool get manual => status == UpdateStatus.paused && error == null;
  double get progress => bytes == 0
      ? (ready ? 1 : 0)
      : ((completed + received) / bytes).clamp(0, 1);
  Duration? get eta => rate > 0
      ? Duration(
          seconds: ((bytes - completed - received).clamp(0, bytes) / rate)
              .ceil(),
        )
      : null;
  Map<String, dynamic> toJson() => {
    'version': module.version,
    'group': group,
    'manual': manual,
    'error': error,
    'failed': status == UpdateStatus.failed,
  };
}

/// Only metadata transitions hold the lock. Mobile downloads run in parallel,
/// with one writer per digest even when several packs share a file.
class UpdateQueue {
  UpdateQueue(
    this.downloads,
    this.service,
    this.resources,
    this.history,
    this.notify,
  );
  final DownloadManager downloads;
  final UpdateManifestService service;
  final ResourceManager resources;
  final UpdateHistoryRepository history;
  final VoidCallback notify;
  UpdateStore get store => service.store;
  final jobs = <String, Transfer>{};
  final _writers = <String, Transfer>{};
  final completed = <String>{};
  String? apkDigest;
  UpdateManifest? _manifest;
  UpdatePreferences _prefs = const UpdatePreferences();
  bool _stopped = false;
  Future<void> _tail = Future.value();
  Future<void> serial(Future<void> Function() action) {
    final done = Completer<void>();
    _tail = _tail.then((_) async {
      try {
        await action();
        done.complete();
      } catch (error, stack) {
        done.completeError(error, stack);
      }
    });
    return done.future;
  }

  Future<void> restore(
    UpdateManifest? manifest,
    ModuleRelease? app,
    UpdatePreferences prefs,
  ) async {
    _prefs = prefs;
    _manifest = manifest;
    final data = await store.load('queue');
    if (app?.distribution == 'apk' &&
        data['apk'] == app!.files.single.sha256 &&
        await store.apk.exists()) {
      apkDigest = data['apk'];
    } else if (await store.apk.exists()) {
      await store.apk.delete();
    }
    final saved = data['jobs'] as Map?;
    if (manifest == null ||
        saved == null ||
        data['channel'] != manifest.channel)
      return;
    for (final id in saved.keys) {
      final module = id == 'core' ? app : manifest.resources[id];
      final row = saved[id];
      if (module == null ||
          row['version'] != module.version ||
          (id != 'core' &&
              (!resources.compatible(module) ||
                  resources.installedVersion(id) == module.version)))
        continue;
      final job = Transfer(module, row['group']);
      if (row['manual'] == true) job.status = UpdateStatus.paused;
      if (row['failed'] == true) {
        job.status = UpdateStatus.failed;
        job.error = row['error'];
      }
      jobs[id] = job;
    }
    if (jobs.isNotEmpty) await reconsider(prefs);
  }

  Future<void> reconcile(UpdateManifest manifest, ModuleRelease? app) async {
    // Publishing an unrelated module must not reset another pack's partial bytes.
    for (final job in jobs.values.toList()) {
      final id = job.module.id;
      final next = id == 'core' ? app : manifest.resources[id];
      if (next?.fingerprint != job.module.fingerprint) await cancel(id);
    }
    await serial(() async {
      _manifest = manifest;
    });
  }

  Future<void> _save() async {
    await store.save('queue', {
      'channel': _manifest?.channel,
      'jobs': jobs,
      'apk': apkDigest,
    });
    notify();
  }

  Future<String?> _blocked() async {
    final state = WidgetsBinding.instance.lifecycleState;
    if ((!_prefs.background ||
            _prefs.chargingOnly ||
            _prefs.channel == 'internal') &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden))
      return 'background';
    final networks = await downloads.networks();
    if (networks.isEmpty || networks.every((item) => item == 'none'))
      return 'offline';
    if ((_prefs.wifiOnly || !_prefs.mobileData) &&
        !networks.contains('wifi') &&
        !networks.contains('ethernet'))
      return 'wifi';
    if (_prefs.chargingOnly && !await downloads.charging()) return 'charging';
    return null;
  }

  Future<void> reconsider(UpdatePreferences prefs) => serial(() async {
    final different =
        prefs.background != _prefs.background ||
        prefs.chargingOnly != _prefs.chargingOnly ||
        prefs.wifiOnly != _prefs.wifiOnly ||
        prefs.notifications != _prefs.notifications;
    _prefs = prefs;
    if (jobs.isEmpty) return;
    final reason = await _blocked();
    for (final job in jobs.values) {
      if (job.manual || job.status == UpdateStatus.failed || job.ready)
        continue;
      if ((different || reason != null) && job.active)
        await _stop(job, cancel: false);
      if (!job.active) {
        job.status = reason == null ? UpdateStatus.queued : UpdateStatus.paused;
        job.error = reason;
      }
    }
    await _save();
    _pump();
  });

  Future<void> enqueue(
    UpdateManifest manifest,
    List<ModuleRelease> plan,
    String group,
  ) => serial(() async {
    if (plan.isEmpty) return;
    if (jobs.isNotEmpty && manifest.digest != _manifest?.digest)
      throw const UpdateFailure('incompatible');
    _manifest = manifest;
    final blocked = await _blocked();
    final unique = <String>{};
    var required = 0;
    for (final module in [...jobs.values.map((job) => job.module), ...plan]) {
      for (final file in module.files) {
        if (!unique.add(file.sha256) || resources.includes(file)) continue;
        final partial = store.partial(file.sha256);
        final present = await partial.exists() ? await partial.length() : 0;
        required += file.size - present.clamp(0, file.size);
      }
    }
    final free = await downloads.availableStorage();
    if (free != null && free < required) throw const UpdateFailure('storage');
    for (final module in plan) {
      final job = jobs.putIfAbsent(module.id, () => Transfer(module, group));
      if (job.group != group && job.module.id != 'core') {
        final previousGroup = job.group;
        for (final peer in jobs.values.where(
          (peer) => peer.group == previousGroup,
        )) {
          peer.group = group;
        }
      }
      if (job.active || job.ready || job.manual) continue;
      job.status = blocked == null ? UpdateStatus.queued : UpdateStatus.paused;
      job.error = blocked;
      completed.remove(module.id);
    }
    await _save();
    _pump();
  });

  void _pump() {
    if (_stopped) return;
    var remaining = 3 - jobs.values.where((job) => job.active).length;
    for (final job in jobs.values) {
      if (remaining == 0) break;
      if (job.active || job.ready || job.status != UpdateStatus.queued)
        continue;
      if (job.module.files.any((f) => _writers.containsKey(f.sha256))) continue;
      for (final file in job.module.files) {
        _writers[file.sha256] = job;
      }
      job.active = true;
      remaining--;
      unawaited(
        _run(job, _manifest!).onError<FileSystemException>((_, _) {
          job.status = UpdateStatus.failed;
          job.error = 'storage';
          job.active = false;
          notify();
          _pump();
        }),
      );
    }
  }

  Future<void> _run(Transfer job, UpdateManifest manifest) async {
    final module = job.module;
    final files = {for (final f in module.files) f.sha256: f}.values;
    job.completed = job.received = 0;
    job.bytes = files.fold(0, (total, f) => total + f.size);
    Object? failure;
    try {
      for (final file in files) {
        if (!job.active || _stopped) return;
        if (module.id != 'core' && await resources.verifyObject(file)) {
          job.bytes = (job.bytes - file.size).clamp(0, job.bytes);
          continue;
        }
        for (var attempt = 0; attempt < 2; attempt++) {
          final headers = await service.headers(manifest.channel);
          if (!job.active || _stopped) return;
          final target = store.partial(file.sha256);
          job.status = UpdateStatus.downloading;
          job.runningHash = file.sha256;
          job.received = 0;
          notify();
          await downloads.download(
            id: file.sha256,
            url: file.url,
            target: target,
            size: file.size,
            headers: headers,
            onProgress: (received, speed) {
              if (!job.active) return;
              job.received = received;
              job.rate = speed;
              notify();
            },
          );
          if (!job.active || _stopped) return;
          job.runningHash = null;
          job.status = UpdateStatus.verifying;
          job.rate = 0;
          notify();
          final valid = module.id == 'core'
              ? await UpdateVerifier.matches(target, file)
              : await resources.stage(file, target);
          if (!job.active || _stopped) return;
          if (!valid) {
            if (await target.exists()) await target.delete();
            if (attempt == 0) continue;
            throw const UpdateFailure('verification');
          }
          if (module.id == 'core') await target.rename(store.apk.path);
          job.completed += file.size;
          job.received = 0;
          break;
        }
      }
    } on Object catch (error) {
      failure = error;
    } finally {
      await serial(() async {
        _writers.removeWhere((_, owner) => identical(owner, job));
        if (!job.active || _stopped || jobs[module.id] != job) {
          _pump();
          return;
        }
        job.runningHash = null;
        job.active = false;
        job.rate = 0;
        try {
          if (failure != null) throw failure;
          job.ready = true;
          job.status = UpdateStatus.queued;
          if (module.id == 'core') {
            apkDigest = module.files.single.sha256;
            jobs.remove(module.id);
          } else {
            await _activateReady(_manifest!);
          }
        } on Object catch (error) {
          final code = updateError(error);
          job.ready = false;
          if (code == 'cancelled') {
            for (final peer in jobs.values.where(
              (peer) => peer.group == job.group,
            )) {
              await _stop(peer, cancel: true);
            }
            _dropGroup(job.group);
          } else if (code == 'offline' && await _blocked() != null) {
            job.status = UpdateStatus.paused;
            job.error = code;
          } else {
            job.status = UpdateStatus.failed;
            job.error = code;
            await history.add(
              module.id,
              module.version,
              module.notes,
              status: UpdateStatus.failed,
            );
          }
        } finally {
          await _save();
          _pump();
        }
      });
    }
  }

  Future<void> _activateReady(UpdateManifest manifest) async {
    for (final group in jobs.values.map((job) => job.group).toSet()) {
      final batch = jobs.values.where((job) => job.group == group).toList();
      if (batch.isEmpty || batch.any((job) => !job.ready)) continue;
      final ids = batch.map((job) => job.module.id).toSet();
      if (batch.any(
        (job) => job.module.dependencies.keys.any(
          (id) => !ids.contains(id) && jobs.containsKey(id),
        ),
      ))
        continue;
      await service.headers(manifest.channel);
      for (final job in batch) {
        job.status = UpdateStatus.installing;
      }
      notify();
      await resources.activate(manifest, ids);
      for (final job in batch) {
        final module = job.module;
        jobs.remove(module.id);
        completed.add(module.id);
        await history.add(module.id, module.version, module.notes);
      }
    }
  }

  Future<void> _stop(Transfer job, {required bool cancel}) async {
    job.active = false;
    job.rate = 0;
    if (job.runningHash case final hash?) {
      await (cancel ? downloads.cancel(hash) : downloads.pause(hash));
      job.runningHash = null;
    }
  }

  Future<void> pause(String id) => serial(() async {
    final job = jobs[id];
    if (job == null) return;
    for (final item in jobs.values.where(
      (j) => j.group == job.group && !j.ready,
    )) {
      await _stop(item, cancel: false);
      item.status = UpdateStatus.paused;
      item.error = null;
    }
    await _save();
    _pump();
  });

  Future<void> resume(String id) => serial(() async {
    final job = jobs[id];
    if (job == null) return;
    final blocked = await _blocked();
    for (final item in jobs.values.where(
      (j) => j.group == job.group && !j.ready && !j.active,
    )) {
      item.status = blocked == null ? UpdateStatus.queued : UpdateStatus.paused;
      item.error = blocked;
    }
    await _save();
    _pump();
  });

  void _dropGroup(String group) =>
      jobs.removeWhere((_, job) => job.group == group);

  Future<void> cancel(String id) => serial(() async {
    final group = jobs[id]?.group;
    if (group == null) {
      if (id == 'core' && apkDigest != null) await discardApk();
      return;
    }
    final batch = jobs.values.where((job) => job.group == group).toList();
    for (final job in batch) {
      await _stop(job, cancel: true);
    }
    _dropGroup(group);
    for (final job in batch) {
      for (final file in job.module.files) {
        if (jobs.values.any(
          (other) => other.module.files.any((f) => f.sha256 == file.sha256),
        ))
          continue;
        await downloads.cancel(file.sha256);
        final part = store.partial(file.sha256);
        if (await part.exists()) await part.delete();
      }
    }
    await _save();
    _pump();
  });

  Future<void> discardApk() async {
    apkDigest = null;
    if (await store.apk.exists()) await store.apk.delete();
    await _save();
  }

  Future<void> prune({bool clear = false, bool discardPackage = false}) =>
      serial(() async {
        if (jobs.isNotEmpty || _writers.isNotEmpty) return;
        if (clear) {
          await downloads.clearCache();
          if (discardPackage) await discardApk();
        }
        final keep = resources.hashes;
        await store.prune(
          objects: keep,
          receipts: {...resources.receipts, ...service.receipts},
          partials: {},
          clear: clear,
        );
        resources.forgetPruned(keep);
      });

  void stop() {
    _stopped = true;
  }
}
