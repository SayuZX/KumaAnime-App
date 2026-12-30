import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/notifications/download_notifications.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';
import 'package:path_provider/path_provider.dart';

import '../content.dart';
import 'queue.dart';
import 'storage.dart';

class ContentDownloads extends ChangeNotifier {
  ContentDownloads._();
  static final instance = ContentDownloads._();
  final _usage = NChatUsage.instance;
  final _settings = NChatSettings.instance;
  final _social = SocialService.instance;
  bool _started = false;
  bool _openingFailed = false;
  int _revision = 0;
  bool get failed => _openingFailed || queue?.storageError == true;
  bool get unavailable => _started && _owner == null;
  DownloadQueue? _queue;
  DownloadQueue? get queue => _owner == _identity ? _queue : null;
  String? _owner;
  Future<void> _opening = Future.value();
  late final _notifications = DownloadNotifications(
    member: () => _social.memberUid,
    background: () => _usage.background,
  );
  bool get _usingAuth =>
      FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile;
  String? get _identity {
    if (_usingAuth) {
      final user = FirebaseAuth.instance.currentUser;
      if (user != null)
        return '${user.isAnonymous ? 'guest' : 'member'}:${user.uid}';
    }
    final uid = _social.uid;
    if (!_social.isReady || _social.isOnline || uid == null || uid.isEmpty)
      return null;
    return 'device:$uid';
  }

  void start() {
    if (_started) return;
    _started = true;
    _usage.start();
    _usage.addListener(_policy);
    _settings.addListener(_policy);
    _social.profileNotifier.addListener(_sync);
    if (_usingAuth) FirebaseAuth.instance.userChanges().listen((_) => _sync());
    _sync();
  }

  void retry() => _sync(reopen: true);

  void _sync({bool reopen = false}) {
    final next = _identity;
    if (!reopen && next == _owner) return;
    final revision = ++_revision;
    _owner = next;
    _openingFailed = false;
    _notifications.cancel();
    final last = _queue;
    _queue = null;
    last?.removeListener(_changed);
    final closing = last?.close();
    _opening = _opening.then((_) async {
      try {
        await closing;
        if (next == null || revision != _revision) return;
        await _usage.refreshNetwork();
        final store = await DownloadStore.open(next);
        final queue = DownloadQueue(
          store: store,
          resolve: (id, unitId, abort) => ContentRepository.instance.resolve(
            id,
            unitId,
            refresh: true,
            abortTrigger: abort,
          ),
          available: _usage.availableSpace,
          recordTraffic: (bytes) {
            final uid = _social.memberUid;
            if (uid != null && next == _identity)
              _usage.transfer(uid, down: bytes, kind: TrafficKind.media);
          },
          finished: (entry) {
            if (revision == _revision && next == _identity) {
              _notifications.complete(saved: entry.saved);
            }
          },
          wifiOnly: Platform.isAndroid || Platform.isIOS,
          limit: currentUserSettings?.useQueuedDownloads == true ? 1 : 2,
        );
        try {
          await queue.restore(_retention);
          if (revision != _revision || next != _identity) return;
          _openingFailed = false;
          _queue = queue;
          queue.addListener(_changed);
          _policy();
        } finally {
          if (_queue != queue) await queue.close();
        }
      } on HiveError {
        _openingFailed = true;
      } on FileSystemException {
        _openingFailed = true;
      } on MissingPlatformDirectoryException {
        _openingFailed = true;
      } on PlatformException {
        _openingFailed = true;
      } on MissingPluginException {
        _openingFailed = true;
      } finally {
        if (revision == _revision) notifyListeners();
      }
    });
    scheduleMicrotask(notifyListeners);
  }

  int get _retention =>
      _settings.loaded &&
          _settings.owner == _social.memberUid &&
          _settings.flag('autoCleanup')
      ? _settings.number('retentionDays')
      : 0;
  void _changed() => notifyListeners();
  void _policy() {
    queue?.network(
      wifi: _usage.network == NChatNetwork.wifi,
      blockBackground:
          _usage.background &&
          (_settings.flag('disableBackgroundDownloads') ||
              _settings.flag('dataSaver') ||
              _settings.flag('lowBandwidth')),
      retentionDays: _retention,
    );
  }

  Future<ContentUnit?> local(String id, String unitId) async {
    start();
    _sync();
    final revision = _revision;
    await _opening;
    final current = queue;
    if (current == null || revision != _revision) return null;
    final unit = await current.local(id, unitId);
    return current == queue ? unit : null;
  }
}
