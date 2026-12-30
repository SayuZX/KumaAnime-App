part of 'download_manager.dart';

const _group = 'nova-updates';
const _silent = 'nova-updates-silent';
const _groups = [_group, _silent];
const _partial = 'nova-updates/partial';

final class _NativeTransfers {
  late final _downloader = bd.FileDownloader();
  final _waiting = <String, _NativeWait>{};
  late Directory _temporary;

  Future<void> initialize() async {
    final support = await getApplicationSupportDirectory();
    _temporary = Directory('${support.path}/nova-updates/native');
    await _downloader.ready;
    for (final group in _groups) {
      _downloader.registerCallbacks(
        group: group,
        taskStatusCallback: _status,
        taskProgressCallback: _progress,
      );
      // Foreground partials can already exist. File existence alone never
      // means a background task completed.
      await _downloader.trackTasksInGroup(group, markDownloadedComplete: false);
    }
    final settings = await _downloader.configure(
      globalConfig: [
        (
          bd.Config.holdingQueue,
          (_maxConcurrent, _maxConcurrent, _maxConcurrent),
        ),
        (bd.Config.requestTimeout, _timeout),
        (bd.Config.checkAvailableSpace, 16),
      ],
      androidConfig: (bd.Config.tempFilePath, _temporary.path),
      iOSConfig: (bd.Config.excludeFromCloudBackup, true),
    );
    for (final (key, error) in settings) {
      if (error.isNotEmpty) throw StateError('Download setting $key: $error');
    }
    await _downloader.resumeFromBackground();
    for (final group in _groups) {
      final stale = await _downloader.database.allRecordsOlderThan(
        const Duration(days: 7),
        group: group,
      );
      final finished = stale
          .where((record) => record.status.isFinalState)
          .map((record) => record.taskId);
      if (finished.isNotEmpty)
        await _downloader.database.deleteRecordsWithIds(finished);
    }
  }

  Future<void> requestNotifications() async {
    final permissions = _downloader.permissions;
    const type = bd.PermissionType.notifications;
    if (await permissions.status(type) != bd.PermissionStatus.granted) {
      await permissions.request(type);
    }
  }

  Future<void> reconcilePolicy({
    required bool wifiOnly,
    required bool background,
  }) async {
    for (final group in _groups) {
      for (final task in await _downloader.allTasks(group: group)) {
        if (_waiting.containsKey(task.taskId)) continue;
        if (task.requiresWiFi != wifiOnly || !background) {
          // Recovered jobs may still be running with the old cellular policy.
          // Newly enqueued jobs always use a per-task (not global) constraint.
          await _cancel(task.taskId);
        }
      }
    }
  }

  void _configureNotifications() {
    final strings = noticeStrings();
    _downloader.configureNotificationForGroup(
      _group,
      running: bd.TaskNotification(
        'Nova',
        '${strings.ncNoticeDownloading} · {progress}',
      ),
      // Native groups also count paused and cancelled tasks as finished.
      // Only the controller can report success after the verification step.
      error: bd.TaskNotification('Nova', strings.usIssueDownloading),
      progressBar: true,
      groupNotificationId: _group,
    );
  }

  void _status(bd.TaskStatusUpdate update) {
    final waiting = _waiting[update.task.taskId];
    if (waiting == null || !waiting.accepts(update.task)) return;
    waiting.sinceEvent.reset();
    if (update.status.isFinalState || update.status == bd.TaskStatus.paused) {
      if (update.exception is bd.TaskFileSystemException)
        waiting.failure = 'storage';
      if (update.exception case bd.TaskHttpException(
        httpResponseCode: 401 || 403,
      )) {
        waiting.failure = 'unauthorized';
      }
      waiting.result.complete(update.status);
    }
  }

  void _progress(bd.TaskProgressUpdate update) {
    final waiting = _waiting[update.task.taskId];
    if (waiting == null || !waiting.accepts(update.task)) return;
    waiting.sinceEvent.reset();
    final job = waiting.job;
    final fraction = update.progress;
    if (!fraction.isFinite || fraction <= 0 || fraction >= 1) return;
    if (update.hasExpectedFileSize && update.expectedFileSize != job.size) {
      waiting.failure = 'verification';
      waiting.result.complete(bd.TaskStatus.failed);
      return;
    }
    final speed = update.networkSpeed;
    job.onProgress(
      (fraction * job.size).round(),
      speed > 0 && speed.isFinite ? speed * 1e6 : 0,
    );
  }

  Future<void> download(_Job job, bool wifiOnly, bool notifications) async {
    final id = '$_group-${job.id}';
    if (notifications) _configureNotifications();
    final task = bd.DownloadTask(
      taskId: id,
      url: job.url.toString(),
      baseDirectory: bd.BaseDirectory.applicationSupport,
      directory: _partial,
      filename: '${job.id}.part',
      group: notifications ? _group : _silent,
      headers: const {'Accept-Encoding': 'identity'},
      requiresWiFi: wifiOnly,
      allowPause: true,
      retries: _retries,
      updates: bd.Updates.statusAndProgress,
      metaData: DateTime.now().microsecondsSinceEpoch.toString(),
    );
    if (await task.filePath() != job.target.path)
      throw ArgumentError('Invalid update staging path');
    var waiting = _NativeWait(job, task.metaData);
    _waiting[id] = waiting;
    try {
      var active = await _downloader.taskForId(id);
      if (active != null &&
          (active.url != task.url ||
              active.filename != task.filename ||
              (Platform.isIOS && active.requiresWiFi != task.requiresWiFi))) {
        await _cancel(id);
        active = null;
      }
      final record = await _downloader.database.recordForId(id);
      if (await job.target.exists() && await job.target.length() == job.size)
        return;
      job.checkStopped();
      // A paused or failed-resumable row may survive a process death without
      // a corresponding Dart record. The native engine refuses to resume an
      // already running task; in that case reattach to its original token.
      // URLSession resume data includes the old allowsCellularAccess flag.
      final recover =
          active != null ||
          (record != null &&
              record.task.url == task.url &&
              (!Platform.isIOS || record.task.requiresWiFi == wifiOnly));
      if (!recover || !await _downloader.resume(task)) {
        if (active != null &&
            record?.status != bd.TaskStatus.paused &&
            active.group == task.group) {
          waiting.token = active.metaData;
          if (record != null && record.progress > 0 && record.progress < 1) {
            job.onProgress((record.progress * job.size).round(), 0);
          }
        } else {
          if (active != null) await _cancel(id);
          job.checkStopped();
          if (!await _downloader.enqueue(task))
            throw const UpdateFailure('download');
        }
      }
      var status = await _waitForResult(id, waiting);
      if (status == null) {
        await _cancel(id);
        job.checkStopped();
        final replacement = task.copyWith(
          metaData: DateTime.now().microsecondsSinceEpoch.toString(),
        );
        waiting = _NativeWait(job, replacement.metaData);
        _waiting[id] = waiting;
        if (!await _downloader.enqueue(replacement))
          throw const UpdateFailure('download');
        status = await _waitForResult(id, waiting);
        if (status == null) await _cancel(id);
      }
      job.checkStopped();
      if (waiting.failure case final failure?) {
        if (failure == 'verification') await _cancel(id);
        throw UpdateFailure(failure);
      }
      if (status == bd.TaskStatus.canceled)
        throw const UpdateFailure('cancelled');
      if (status == bd.TaskStatus.notFound && job.url.path.endsWith('.patch'))
        throw const UpdateFailure('patchUnavailable');
      if (status != bd.TaskStatus.complete)
        throw const UpdateFailure('download');
      await _downloader.database.deleteRecordWithId(id);
    } finally {
      try {
        if (job.stop.isCompleted) {
          await stop(job.id, cancel: job.cancelled);
          job.stoppedNatively = true;
        }
      } finally {
        _waiting.remove(id);
      }
    }
  }

  Future<bd.TaskStatus?> _waitForResult(String id, _NativeWait waiting) async {
    final done = Future.any([
      waiting.result.future,
      waiting.job.stop.future.then((_) => bd.TaskStatus.canceled),
    ]);
    while (true) {
      final status = await done.timeout(
        const Duration(seconds: 30),
        onTimeout: () => bd.TaskStatus.running,
      );
      if (status != bd.TaskStatus.running) return status;
      // Handle OS termination where no terminal callback reached this engine.
      final record = await _downloader.database.recordForId(id);
      if (record != null &&
          record.task.metaData == waiting.token &&
          (record.status.isFinalState ||
              record.status == bd.TaskStatus.paused)) {
        return record.status;
      }
      final missing = await _downloader.taskForId(id) == null;
      if (missing || waiting.sinceEvent.elapsed > const Duration(minutes: 2)) {
        final target = waiting.job.target;
        return await target.exists() &&
                await target.length() == waiting.job.size
            ? bd.TaskStatus.complete
            : null;
      }
    }
  }

  Future<void> _cancel(String id) async {
    if (!await _downloader.cancelTaskWithId(id) &&
        await _downloader.taskForId(id) != null) {
      throw StateError('Unable to stop native transfer');
    }
  }

  Future<void> stop(String hash, {required bool cancel}) async {
    final id = '$_group-$hash';
    final active = await _downloader.taskForId(id);
    if (active != null) {
      if (!cancel) {
        if ((await _downloader.database.recordForId(id))?.status ==
            bd.TaskStatus.paused)
          return;
        final waiting = _waiting[id];
        if (await _downloader.pause(active)) {
          if (waiting == null) return;
          final status = await waiting.result.future.timeout(
            const Duration(seconds: 3),
            onTimeout: () => bd.TaskStatus.running,
          );
          if (status != bd.TaskStatus.running) return;
        }
      }
      await _cancel(id);
    }
    if (cancel) await _downloader.database.deleteRecordWithId(id);
  }

  Future<void> clearCache() async {
    for (final group in _groups) {
      await _downloader.reset(group: group);
      await _downloader.database.deleteAllRecords(group: group);
    }
    if (Platform.isAndroid && await _temporary.exists()) {
      await _temporary.delete(recursive: true);
    }
  }
}

final class _NativeWait(this.job, this.token) {
  final _Job job;
  String token;
  final result = Completer<bd.TaskStatus>();
  final sinceEvent = Stopwatch()..start();
  String? failure;

  bool accepts(bd.Task task) => !result.isCompleted && task.metaData == token;
}
