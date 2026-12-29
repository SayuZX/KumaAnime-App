import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;

import '../content.dart';
import 'permission.dart';
import 'storage.dart';
import 'transfer.dart';

typedef DownloadResolver = Future<ContentUnit> Function(
  String id,
  String unitId,
  Future<void> cancel,
);

enum DownloadWait { wifi, foreground }

class _Run {
  final abort = Completer<void>();
  final done = Completer<void>();
  http.Client? client;
  void cancel() {
    if (abort.isCompleted) return;
    abort.complete();
    client?.close();
  }
}

/// Each active slot owns exactly one resolver/HTTP client, including during
/// cancellation. A resume must wait until the old file handle is released.
class DownloadQueue extends ChangeNotifier {
  DownloadQueue({
    required this.store,
    required this.resolve,
    required this.available,
    required this.recordTraffic,
    required this.finished,
    required this.wifiOnly,
    required this.limit,
    this.client = downloadClient,
    this.now = DateTime.now,
  });
  final DownloadStore store;
  final DownloadResolver resolve;
  final Future<int?> Function() available;
  final void Function(int bytes) recordTraffic;
  final void Function(DownloadEntry entry) finished;
  final http.Client Function() client;
  final DateTime Function() now;
  final _entries = <(String, String), DownloadEntry>{};
  final _active = <DownloadEntry, _Run>{};
  final _committing = <DownloadEntry>{};
  final _removing = <DownloadEntry, Future<void>>{};
  final usedBytes = ValueNotifier<int>(0);
  int? free;
  bool wifiOnly;
  int limit;
  bool _wifi = false,
      _backgroundBlocked = false,
      _closed = false,
      _initialized = false;
  int _retentionDays = 0;
  Timer? _cleanup;
  DateTime? _nextCleanup;
  bool storageError = false;
  DownloadWait? get waiting => _backgroundBlocked
      ? DownloadWait.foreground
      : wifiOnly && !_wifi
      ? DownloadWait.wifi
      : null;
  Iterable<DownloadEntry> get entries => _entries.values;
  DownloadEntry? find(String id, String unitId) => _entries[(id, unitId)];
  bool _valid(DownloadEntry e) => !_closed && find(e.item.id, e.unit.id) == e;

  Future<void> restore(int retentionDays) async {
    final options = store.box.get(DownloadStore.settingsKey);
    if (options case {'wifi': bool wifi, 'limit': int slots}
        when slots >= 1 && slots <= 4) {
      wifiOnly = wifi;
      limit = slots;
    }
    _retentionDays = retentionDays;
    final saved = await store.restore(now(), retentionDays);
    for (final e in saved) {
      _entries[(e.item.id, e.unit.id)] = e;
      usedBytes.value += e.bytes;
    }
    free = await available();
  }

  void network({
    required bool wifi,
    required bool blockBackground,
    required int retentionDays,
  }) {
    if (_closed) return;
    if (_initialized &&
        wifi == _wifi &&
        blockBackground == _backgroundBlocked &&
        _retentionDays == retentionDays &&
        (_nextCleanup == null || _nextCleanup!.isAfter(now())))
      return;
    _initialized = true;
    final before = waiting;
    final resumed = _backgroundBlocked && !blockBackground;
    _wifi = wifi;
    _backgroundBlocked = blockBackground;
    _retentionDays = retentionDays;
    _reconcile();
    if (resumed) unawaited(refreshSpace());
    if (before != waiting) notifyListeners();
  }

  Future<void> configure({bool? wifi, int? slots}) async {
    if (_closed) return;
    wifiOnly = wifi ?? wifiOnly;
    limit = (slots ?? limit).clamp(1, 4);
    _reconcile();
    notifyListeners();
    try {
      await store.box.put(DownloadStore.settingsKey, {
        'wifi': wifiOnly,
        'limit': limit,
      });
    } on HiveError {
      _storageFailed();
    } on FileSystemException {
      _storageFailed();
    }
  }

  Future<int> enqueue(
    ContentItem item,
    Iterable<ContentUnit> units, {
    int? height,
    String? sourceId,
  }) async {
    if (_closed) return 0;
    final selected = <(String, String), DownloadEntry>{};
    final info = offlineItem(item);
    for (final unit in units) {
      final id = (item.id, unit.id);
      if (_entries.containsKey(id) ||
          unit.id.isEmpty ||
          unit.provider != item.provider ||
          !(unit.downloadable ||
              !item.readable && unit.sources.any((s) => s.downloadable)))
        continue;
      selected[id] = DownloadEntry(
        info,
        offlineUnit(unit),
        now(),
        height: height,
        sourceId: sourceId,
      );
    }
    if (selected.isEmpty) return 0;
    _entries.addAll(selected);
    _committing.addAll(selected.values);
    try {
      await store.box.putAll({
        for (final entry in selected.values) entry.key: entry.encode(),
      });
    } on HiveError {
      _storageFailed();
    } on FileSystemException {
      _storageFailed();
    }
    _committing.removeAll(selected.values);
    if (_closed) return 0;
    if (storageError) {
      _entries.removeWhere((id, e) => selected[id] == e);
      return 0;
    }
    notifyListeners();
    _pump();
    return selected.length;
  }

  void pause(DownloadEntry entry) {
    if (!_valid(entry) ||
        (entry.state != DownloadState.running &&
            entry.state != DownloadState.queued))
      return;
    _interrupt(entry, DownloadState.paused);
  }

  void resume(DownloadEntry entry) {
    if (!_valid(entry) ||
        (entry.state != DownloadState.paused &&
            entry.state != DownloadState.failed))
      return;
    entry.problem = null;
    entry.updated = now();
    entry.state = DownloadState.queued;
    unawaited(_persist(entry));
    entry.changed();
    _reconcile();
  }

  void _interrupt(DownloadEntry entry, DownloadState next) {
    entry.state = next;
    entry.seconds = entry.rate = null;
    _active[entry]?.cancel();
    unawaited(_persist(entry));
    entry.changed();
  }

  Future<void> remove(DownloadEntry entry) {
    if (!_valid(entry)) return Future.value();
    return _removing[entry] ??= _remove(entry).whenComplete(() {
      _removing.remove(entry);
      _reconcile();
    });
  }

  Future<void> _remove(DownloadEntry entry) async {
    entry.state = DownloadState.removing;
    final run = _active[entry];
    run?.cancel();
    entry.changed();
    await _persist(entry);
    if (run != null) await run.done.future;
    try {
      await store.remove(entry);
      _entries.remove((entry.item.id, entry.unit.id));
      _usage(entry, 0);
      if (!_closed) {
        notifyListeners();
        await refreshSpace();
      }
    } on HiveError {
      _storageFailed();
    } on FileSystemException {
      _storageFailed();
    }
  }

  Future<void> refreshSpace() async {
    final bytes = await available();
    if (!_closed && free != bytes) {
      free = bytes;
      notifyListeners();
    }
  }

  void _storageFailed() {
    if (_closed || storageError) return;
    storageError = true;
    for (final handle in _active.values) {
      handle.cancel();
    }
    _cleanup?.cancel();
    notifyListeners();
  }

  Future<void> _persist(DownloadEntry entry) async {
    try {
      await store.save(entry);
    } on HiveError {
      _storageFailed();
    } on FileSystemException {
      _storageFailed();
    }
  }

  void _reconcile() {
    if (_closed || storageError) return;
    _cleanup?.cancel();
    final at = now();
    DateTime? next;
    for (final entry in entries) {
      if (entry.state == DownloadState.removing) continue;
      final deadline = entry.cleanupDeadline(_retentionDays);
      if (deadline == null) continue;
      if (deadline.isAfter(at)) {
        next = earlier(next, deadline);
      } else {
        unawaited(remove(entry));
      }
    }
    _nextCleanup = next;
    if (next != null) {
      final delay = next.difference(at);
      _cleanup = Timer(
        delay > const Duration(days: 1) ? const Duration(days: 1) : delay,
        _reconcile,
      );
    }
    var remaining = waiting == null ? limit : 0;
    for (final entry in _active.keys) {
      if (entry.state == DownloadState.running && remaining-- <= 0)
        _interrupt(entry, DownloadState.queued);
    }
    _pump();
  }

  void _pump() {
    if (_closed ||
        storageError ||
        !_initialized ||
        waiting != null ||
        _active.length >= limit)
      return;
    for (final entry in entries) {
      if (_active.length >= limit) break;
      if (entry.state != DownloadState.queued ||
          _active.containsKey(entry) ||
          _committing.contains(entry))
        continue;
      final run = _active[entry] = _Run();
      entry.state = DownloadState.running;
      entry.changed();
      unawaited(_run(entry, run));
    }
  }

  void _usage(DownloadEntry entry, int bytes) {
    final delta = bytes - entry.bytes;
    if (delta == 0) return;
    entry.bytes = bytes;
    usedBytes.value += delta;
  }

  Future<void> _run(DownloadEntry entry, _Run run) async {
    void check() {
      if (run.abort.isCompleted ||
          !_valid(entry) ||
          entry.state != DownloadState.running)
        throw DownloadProblem.interrupted;
      if (entry.expired(now())) throw DownloadProblem.expired;
    }

    DownloadProblem? error;
    try {
      final resolved = await resolve(
        entry.item.id,
        entry.unit.id,
        run.abort.future,
      );
      check();
      final plan = DownloadPlan.resolve(
        entry.item,
        resolved,
        unitId: entry.unit.id,
        now: now(),
        height: entry.height,
        sourceId: entry.sourceId,
      );
      if (entry.fingerprint != plan.fingerprint) {
        await store.clear(entry);
        _usage(entry, 0);
        entry.sizes = const [];
        entry.total = 0;
        entry.progress = null;
      }
      check();
      entry.unit = entry.item.readable
          ? ContentUnit.fromMap({
              ...plan.unit.data,
              'pageCount': plan.assets.length,
            })
          : plan.unit;
      entry.expiresAt = plan.expiresAt;
      entry.fingerprint = plan.fingerprint;
      entry.credits = [for (final asset in plan.assets) ?asset.credit];
      await store.prepare(entry);
      await _persist(entry);
      check();
      _reconcile();
      check();
      var transfer = AssetTransfer(run.client = client(), check, recordTraffic);
      final sizes = List<int>.filled(plan.assets.length, 0);
      final watch = Stopwatch()..start();
      var complete = 0, lastUpdate = -300, firstByte = -1;
      for (var i = 0; i < plan.assets.length; i++) {
        check();
        final asset = plan.assets[i];
        final file = store.asset(entry, i);
        if (await FileSystemEntity.isLink(file.path))
          throw DownloadProblem.storage;
        if (await file.exists()) {
          final length = await file.length();
          check();
          if (length > 0 &&
              (i >= entry.sizes.length || entry.sizes[i] == length)) {
            sizes[i] = length;
            complete += length;
            continue;
          }
          await file.delete();
        }
        try {
          sizes[i] = await transfer.fetch(
            asset,
            file,
            available: available,
            progress: (bytes, total) {
              firstByte = firstByte < 0 ? complete + bytes : firstByte;
              final elapsed = watch.elapsedMilliseconds;
              if (elapsed - lastUpdate < 300) return;
              lastUpdate = elapsed;
              _usage(entry, complete + bytes);
              final fraction = total == null ? 0.0 : bytes / total;
              final video = !entry.item.readable;
              entry.total = video && i == 0 ? total ?? 0 : 0;
              entry.progress = video
                  ? (i > 0
                        ? 1.0
                        : total == null
                        ? null
                        : fraction)
                  : (i + fraction) / plan.assets.length;
              final transferred = entry.bytes - firstByte;
              final left = video
                  ? (i == 0 && total != null ? total - bytes : 0)
                  : i == 0
                  ? 0
                  : (complete / i * (plan.assets.length - i) - bytes).round();
              entry.rate = elapsed > 0 && transferred > 0
                  ? (transferred * 1000 / elapsed).round()
                  : null;
              entry.seconds = elapsed > 0 && transferred > 0 && left > 0
                  ? (left * elapsed / 1000 / transferred).ceil()
                  : null;
              if (_valid(entry)) entry.changed();
            },
          );
        } on DownloadProblem catch (e) {
          if (entry.item.readable && e == DownloadProblem.invalid) {
            await _discardPartial(file);
          }
          if (!captionFormats.contains(asset.format) ||
              e == DownloadProblem.interrupted ||
              e == DownloadProblem.expired ||
              e == DownloadProblem.storage)
            rethrow;
          transfer = await _skipCaption(run, file, check);
        } on http.ClientException {
          if (!captionFormats.contains(asset.format)) rethrow;
          transfer = await _skipCaption(run, file, check);
        } on TimeoutException {
          if (!captionFormats.contains(asset.format)) rethrow;
          transfer = await _skipCaption(run, file, check);
        } on SocketException {
          if (!captionFormats.contains(asset.format)) rethrow;
          transfer = await _skipCaption(run, file, check);
        }
        complete += sizes[i];
      }
      check();
      _usage(entry, complete);
      entry.sizes = sizes;
      entry.total = complete;
      entry.progress = 1;
      entry.state = DownloadState.saved;
    } on DownloadProblem catch (problem) {
      error = problem;
    } on ContentFailure catch (failure) {
      error = failure.code == 'permission-denied'
          ? DownloadProblem.rights
          : DownloadProblem.unavailable;
    } on FileSystemException catch (failure) {
      error = failure.osError?.errorCode == 28
          ? DownloadProblem.space
          : DownloadProblem.storage;
    } on http.ClientException {
      error = DownloadProblem.unavailable;
    } on IOException {
      error = DownloadProblem.unavailable;
    } on TimeoutException {
      error = DownloadProblem.unavailable;
    } finally {
      run.client?.close();
      try {
        if (_valid(entry) &&
            entry.state != DownloadState.removing &&
            !storageError) {
          if (error == DownloadProblem.rights ||
              error == DownloadProblem.expired ||
              error == DownloadProblem.invalid && !entry.item.readable) {
            await store.clear(entry);
            _usage(entry, 0);
          } else if (!entry.saved) {
            _usage(entry, await store.measure(entry));
          }
          if (!run.abort.isCompleted && _valid(entry)) {
            if (error != null) {
              entry.state = DownloadState.failed;
              entry.problem = error;
            }
            entry.seconds = entry.rate = null;
            entry.updated = now();
            await _persist(entry);
            if (!run.abort.isCompleted && _valid(entry) && !storageError) {
              entry.changed();
              notifyListeners();
              finished(entry);
              unawaited(refreshSpace());
            }
          }
        }
      } on FileSystemException {
        _storageFailed();
      } finally {
        _active.remove(entry);
        run.done.complete();
        _reconcile();
      }
    }
  }

  Future<AssetTransfer> _skipCaption(
    _Run run,
    File file,
    void Function() check,
  ) async {
    check();
    run.client?.close();
    await _discardPartial(file);
    check();
    return AssetTransfer(run.client = client(), check, recordTraffic);
  }

  Future<void> _discardPartial(File file) async {
    for (final suffix in ['.part', '.validator']) {
      final extra = File('${file.path}$suffix');
      if (await extra.exists()) await extra.delete();
    }
  }

  Future<ContentUnit?> local(String id, String unitId) async {
    final entry = find(id, unitId);
    if (entry == null || !_valid(entry) || !entry.saved) return null;
    if (entry.expired(now())) {
      await remove(entry);
      return null;
    }
    ContentUnit? local;
    try {
      local = await store.local(entry);
    } on FileSystemException {
      return null;
    }
    if (!_valid(entry) || !entry.saved || entry.expired(now())) return null;
    if (local == null) {
      try {
        final bytes = await store.measure(entry);
        if (!_valid(entry) || !entry.saved) return null;
        _usage(entry, bytes);
      } on FileSystemException {
        return null;
      }
      entry.state = DownloadState.failed;
      entry.problem = DownloadProblem.invalid;
      entry.updated = now();
      await _persist(entry);
      entry.changed();
      if (!_closed) {
        notifyListeners();
        _reconcile();
      }
    }
    return local;
  }

  Future<void> close() async {
    _closed = true;
    _cleanup?.cancel();
    for (final run in _active.values) {
      run.cancel();
    }
    await Future.wait([
      ..._active.values.map((r) => r.done.future),
      ..._removing.values,
    ]);
    await store.box.close();
    usedBytes.dispose();
    dispose();
  }
}
