import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart' as bd;
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart'
    show noticeStrings;
import 'package:path_provider/path_provider.dart';

import '../models/update_state.dart' show UpdateFailure;

part 'foreground_transfer.dart';
part 'native_transfers.dart';

const _maxConcurrent = 3;
const _retries = 3;
const _timeout = Duration(seconds: 30);

typedef _Progress = void Function(int received, double bytesPerSecond);

/// Owns transfer state only. A completed file is still untrusted until the
/// update controller verifies its digest against the signed manifest.
class DownloadManager {
  DownloadManager({HttpClient Function()? clientFactory})
    : _clientFactory = clientFactory ?? HttpClient.new;

  static const platformChannel = MethodChannel('kumaanime.app/nova_updates');
  final HttpClient Function() _clientFactory;
  late final _changes = StreamController<void>.broadcast(
    onListen: _listen,
    onCancel: _detach,
  );
  late AppLifecycleListener _lifecycle;
  late StreamSubscription<List<ConnectivityResult>> _connectivity;
  late StreamSubscription<BatteryState> _battery;
  final _jobs = <String, _Job>{};
  final _queue = Queue<_Job>();
  final _native = Platform.isAndroid || Platform.isIOS
      ? _NativeTransfers()
      : null;
  int _running = 0;
  bool _wifiOnly = false;
  bool _background = false;
  bool _chargingOnly = false;
  bool? _notifications;
  Future<void>? _initializing;

  Stream<void> get changes => _changes.stream;

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    try {
      await _native?.initialize();
    } on Exception {
      _initializing = null;
      rethrow;
    }
  }

  void _listen() {
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.resumed ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden) {
          _changes.add(null);
        }
      },
    );
    _connectivity = Connectivity().onConnectivityChanged.listen(
      _changed,
      onError: _changed,
    );
    _battery = Battery().onBatteryStateChanged.listen(
      _changed,
      onError: _changed,
    );
  }

  void _detach() {
    _lifecycle.dispose();
    unawaited(_connectivity.cancel());
    unawaited(_battery.cancel());
  }

  void _changed(Object? _) => _changes.add(null);

  Future<Set<String>> networks() async => {
    for (final network in await Connectivity().checkConnectivity())
      network.name,
  };

  Future<bool> charging() async => switch (await Battery().batteryState) {
    BatteryState.charging || BatteryState.full => true,
    _ => false,
  };

  Future<int?> availableStorage() async {
    if (_native == null) return null;
    return platformChannel.invokeMethod<int>('availableStorage');
  }

  Future<Map<String, String>> platformInfo() async {
    if (_native == null) return {'platform': Platform.operatingSystem};
    final info = await platformChannel.invokeMapMethod<String, String>(
      'platformInfo',
    );
    if (info == null) throw StateError('Missing platform metadata');
    const distribution = String.fromEnvironment('NOVA_DISTRIBUTION');
    if (Platform.isIOS && distribution == 'testflight') {
      info['distribution'] = distribution;
    }
    if (Platform.isAndroid && distribution == 'play') {
      info['distribution'] = distribution;
    }
    return {...info, 'platform': Platform.operatingSystem};
  }

  Future<void> installApk(
    File file,
    String expectedBuild, {
    required String version,
    required List<Map<String, Object>> parts,
  }) async {
    if (!Platform.isAndroid ||
        (await platformInfo())['distribution'] != 'apk') {
      throw UnsupportedError(
        'APK updates are unavailable for this installation',
      );
    }
    await platformChannel.invokeMethod<void>('installApk', {
      'path': file.path,
      'build': expectedBuild,
      'version': version,
      'parts': parts,
    });
  }

  Future<void> configure({
    required bool wifiOnly,
    required bool background,
    required bool chargingOnly,
    required bool notifications,
  }) async {
    final requestPermission = _notifications == false && notifications;
    final policyChanged =
        _notifications == null ||
        _wifiOnly != wifiOnly ||
        _chargingOnly != chargingOnly ||
        _background != background;
    _wifiOnly = wifiOnly;
    _background = background;
    _chargingOnly = chargingOnly;
    _notifications = notifications;
    final native = _native;
    if (native == null) return;
    await initialize();
    if (policyChanged) {
      await native.reconcilePolicy(
        wifiOnly: wifiOnly,
        background: background && !chargingOnly,
      );
    }
    if (requestPermission) await native.requestNotifications();
  }

  Future<void> download({
    required String id,
    required Uri url,
    required File target,
    required int size,
    required Map<String, String> headers,
    required _Progress onProgress,
  }) async {
    if (url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        size <= 0) {
      throw ArgumentError('An HTTPS URL and positive file size are required');
    }
    if (_jobs.containsKey(id)) throw StateError('Transfer already in progress');
    final job = _Job(id, url, target, size, headers, onProgress);
    _jobs[id] = job;
    _queue.add(job);
    _pump();
    try {
      await job.ready.future;
      job.checkStopped();
      await target.parent.create(recursive: true);
      final length = await target.exists() ? await target.length() : 0;
      if (length > size) await target.delete();
      if (length != size) {
        job.checkStopped();
        // Background task metadata is persistent. Credentials must never be
        // recorded in that database, forwarded on redirect, or logged by it.
        final native = _native;
        if (native != null &&
            _background &&
            !_chargingOnly &&
            headers.isEmpty &&
            length == 0) {
          await initialize();
          job.checkStopped();
          await native.download(job, _wifiOnly, _notifications == true);
        } else {
          if (native != null) {
            await initialize();
            await native.stop(id, cancel: true);
          }
          await _streamDownload(job, _clientFactory);
        }
      }
      job.checkStopped();
      if (await target.length() != size) {
        throw const UpdateFailure('verification');
      }
      job.checkStopped();
      job.onProgress(size, 0);
    } on UpdateFailure catch (failure) {
      if (failure.code == 'verification') job.cancelled = true;
      rethrow;
    } finally {
      try {
        if (job.cancelled && await target.exists()) await target.delete();
      } finally {
        _jobs.remove(id);
        if (job.started) _running--;
        job.done.complete();
        _pump();
      }
    }
  }

  void _pump() {
    while (_queue.isNotEmpty && _running < _maxConcurrent) {
      final job = _queue.removeFirst();
      _running++;
      job.started = true;
      job.ready.complete();
    }
  }

  Future<void> pause(String id) => _stop(id, cancel: false);
  Future<void> cancel(String id) => _stop(id, cancel: true);

  Future<void> _stop(String id, {required bool cancel}) async {
    final job = _jobs[id];
    if (job != null) {
      job.cancelled |= cancel;
      if (!job.stop.isCompleted) job.stop.complete();
      if (_queue.remove(job)) job.ready.complete();
      job.request?.abort();
      job.client?.close(force: true);
      await job.done.future;
    }
    if (_native != null && job?.stoppedNatively != true) {
      await initialize();
      await _native.stop(id, cancel: cancel);
    }
  }

  Future<void> clearCache() async {
    await Future.wait(_jobs.keys.toList().map(cancel));
    if (_native != null) {
      await initialize();
      await _native.clearCache();
    }
  }
}

final class _Job(
  this.id,
  this.url,
  this.target,
  this.size,
  this.headers,
  this.onProgress,
) {
  final String id;
  final Uri url;
  final File target;
  final int size;
  final Map<String, String> headers;
  final _Progress onProgress;
  final ready = Completer<void>();
  final stop = Completer<void>();
  final done = Completer<void>();
  bool started = false;
  bool cancelled = false;
  HttpClient? client;
  HttpClientRequest? request;
  bool stoppedNatively = false;

  void checkStopped() {
    if (stop.isCompleted)
      throw UpdateFailure(cancelled ? 'cancelled' : 'paused');
  }
}
