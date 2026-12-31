import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/messages/deviceMediaService.dart';
import 'package:kumaanime/features/nchat/media/local_media.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/media/coordinator.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/preparation.dart';
import 'package:kumaanime/features/nchat/media/preferences.dart';
import 'package:kumaanime/features/nchat/media/services/media_download_service.dart';

import '../controllers/settings.dart';
import 'cache.dart';
import 'media_policy.dart';
import 'usage.dart';

part 'download_task.dart';

User? get _downloadUser =>
    FirebaseBootstrap.initialized ? FirebaseAuth.instance.currentUser : null;

String? get storageOwner {
  final user = _downloadUser;
  return user == null || user.isAnonymous ? null : user.uid;
}

bool guestSupportRoom(String uid, String room) =>
    uid.isNotEmpty && room == 'support_$uid';

String? downloadOwner(String room) {
  final user = _downloadUser;
  if (user == null || (user.isAnonymous && !guestSupportRoom(user.uid, room)))
    return null;
  return user.uid;
}

class NChatDownloads extends ChangeNotifier {
  NChatDownloads._();
  static final instance = NChatDownloads._();
  final _tasks = <String, NChatDownload>{};
  static const _parallel = 4;
  int _inFlight = 0;
  final _queue = Queue<Completer<bool>>();
  final _removing = <String>{};
  String? _owner;
  bool _guest = false;
  Future<ChatCache>? _cache;
  bool _started = false;
  bool _background = false;
  Timer? _cleanup;
  static NChatSettings get _settings => NChatSettings.instance;

  void start() {
    if (_started || !FirebaseBootstrap.initialized) return;
    _started = true;
    _settings.addListener(_settingsChanged);
    LocalMedia.changes.addListener(_originalChanged);
    MediaCoordinator.instance.onPeerCommitted = (room, message, file) {
      final download = task(room, message);
      if (download.uid == storageOwner) unawaited(download._afterReceive(file));
    };
    NChatUsage.instance.addListener(_networkChanged);
    FirebaseAuth.instance.userChanges().listen((_) => _sync());
    _sync();
    _settingsChanged();
  }

  void _sync() {
    final user = _downloadUser;
    final uid = user?.uid;
    final guest = user?.isAnonymous ?? false;
    if (_owner == uid && _guest == guest) return;
    _cleanup?.cancel();
    final guestCache = _guest ? _cache : null;
    _owner = uid;
    _guest = guest;
    _cache = null;
    final stale = _tasks.values.toList(growable: false);
    _tasks.clear();
    for (final task in stale) {
      task._logout();
    }
    if (guestCache != null) unawaited(_releaseGuest(guestCache, stale));
    _scheduleCleanup();
    scheduleMicrotask(notifyListeners);
  }

  Future<void> _releaseGuest(
    Future<ChatCache> previous,
    List<NChatDownload> stale,
  ) async {
    try {
      final cache = await previous;
      await Future.wait(
        stale.map((t) => t._pending).whereType<Future<File?>>(),
      );
      bool released() => !_guest || cache.uid != _owner;
      if (!released()) return;
      for (final file in await cache.scan()) {
        await cache.remove(file, allowed: released);
      }
      await cache.forgetEvicted(const [], (_) => released());
    } on FileSystemException {
      // An OS eviction or a stale download may have already removed the file.
    } on HiveError {
      // A closed box prevents safe cleanup; guest data is in the OS temp dir.
    } on PlatformException {
      // The cache volume may be unavailable during device shutdown.
    }
  }

  void _networkChanged() {
    final usage = NChatUsage.instance;
    if (_background && !usage.background) _scheduleCleanup();
    _background = usage.background;
    final affected = _tasks.values.where((t) => t.running || t._policyPaused);
    for (final task in affected.toList(growable: false)) {
      if (task.running && !task._permitted) {
        task._suspend(policy: true);
      } else if (task._pending == null) {
        task._resumeIfAllowed();
      }
    }
  }

  void _settingsChanged() {
    NChatUsage.instance.allowBackgroundSync =
        _settings.flag('backgroundSync') &&
        !_settings.flag('lowBandwidth') &&
        !_settings.flag('dataSaver');
    _networkChanged();
    _scheduleCleanup();
  }

  int thumbnailWidth(String room) {
    if (_settings.flag('lowBandwidth')) return 160;
    if (_settings.flag('dataSaver')) return 240;
    return switch (_settings.number('thumbnailQuality', room: room)) {
      1 => 240,
      2 => 960,
      _ => 480,
    };
  }

  Future<ChatCache> cacheFor(String uid) {
    _sync();
    if (uid != _owner) throw const FileSystemException('Account changed');
    final guest = _guest;
    return _cache ??= ChatCache.open(uid, guest: guest).onError((
      Object error,
      StackTrace stack,
    ) {
      if (_owner == uid && _guest == guest) _cache = null;
      Error.throwWithStackTrace(error, stack);
    });
  }

  void _originalChanged() {
    final id = LocalMedia.changedId;
    if (LocalMedia.changedOwner != _owner) return;
    for (final task in _tasks.values) {
      if (!task.original ||
          task._direct ||
          task.running ||
          id != null && id != task._mediaId)
        continue;
      if (task._visible || task.file != null) unawaited(task.cached);
    }
  }

  static String _held(String uid, String id) =>
      'nchat_hold:${cacheDigest(uid)}:$id';

  bool _onHold(String uid, String id) {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) && Hive.box(name).containsKey(_held(uid, id));
  }

  Future<void> holdOriginal(String uid, String id) async {
    final box = await appBox();
    await box.put(_held(uid, id), true);
    for (final task
        in _tasks.values
            .where((t) => t.uid == uid && t.original && t._mediaId == id)
            .toList()) {
      task._held();
    }
  }

  static String cacheId(
    String uid,
    String room,
    ChatMessage message, {
    int width = 0,
  }) => cacheDigest(
    jsonEncode([
      uid,
      room,
      message.id,
      message.mediaUrl,
      message.deleted,
      message.isHiddenFor(uid),
      width,
      if (width > 0) message.extras['thumbnailUrl'],
      if (message.extras['state'] == 'direct') 'direct',
      if (message.extras['viewOnce'] == true) 'once',
    ]),
  );

  NChatDownload task(
    String room,
    ChatMessage message, {
    bool thumbnail = false,
  }) {
    _sync();
    final uid = downloadOwner(room) ?? '';
    final width = thumbnail ? thumbnailWidth(room) : 0;
    final id = cacheId(uid, room, message, width: width);
    // Cache IDs are also Drive manifest keys. Preserve them across upgrades,
    // but never reuse the task or append bytes across metadata revisions.
    final existing = _tasks[id];
    if (existing != null && existing._matches(message)) return existing;
    if (existing != null) {
      existing._retired = true;
      existing._interrupt();
      scheduleMicrotask(existing._removed);
    }
    if (_tasks.length >= 256) {
      final stale = _tasks.entries
          .where((e) => e.value._evictable)
          .take(32)
          .map((e) => e.key)
          .toList(growable: false);
      for (final key in stale) {
        _tasks.remove(key);
      }
    }
    final created = NChatDownload._(this, uid, room, message, id, width);
    created._previous = existing?._pending ?? existing?._previous;
    if (created._valid && created.original && _onHold(uid, created._mediaId!)) {
      created._paused = true;
    }
    _tasks[id] = created;
    if (created._valid || created._previous != null) unawaited(created.cached);
    return created;
  }

  Iterable<NChatDownload> tasksFor(String? room) => _tasks.values.where(
    (task) =>
        task.uid == downloadOwner(task.room) &&
        (room == null || task.room == room),
  );

  bool _transferring(String id) {
    final task = _tasks[id];
    return task != null &&
        (task._pending != null || task._previous != null || task.paused);
  }

  bool active(String id) => _transferring(id) || _removing.contains(id);

  Future<int> remove(
    String uid,
    Iterable<CacheFile> items, {
    String? room,
  }) async {
    final session = cacheFor(uid);
    final cache = await session;
    var bytes = 0;
    try {
      for (final item in items) {
        final id = item.record.id;
        bool ownsFile() =>
            identical(_cache, session) &&
            _guest == _downloadUser?.isAnonymous &&
            uid == downloadOwner(item.record.room);
        if (!ownsFile()) break;
        if (active(id) || (room != null && room != item.record.room)) continue;
        _removing.add(id);
        try {
          if (await cache.remove(
            item,
            allowed: () => ownsFile() && !_transferring(id),
          )) {
            bytes += item.size;
            final task = _tasks[id];
            if (task != null &&
                ownsFile() &&
                (!item.partial || task.file == null)) {
              task._removed();
            }
          }
        } finally {
          _removing.remove(id);
        }
      }
      return bytes;
    } finally {
      notifyListeners();
    }
  }

  void _scheduleCleanup() {
    if (_owner == null || _cleanup?.isActive == true) return;
    _cleanup = Timer(const Duration(seconds: 4), _maintain);
  }

  Future<void> _maintain() async {
    final uid = _owner;
    if (uid == null || _settings.owner != uid || !_settings.flag('autoCleanup'))
      return;
    try {
      final cache = await cacheFor(uid);
      final files = await cache.scan();
      if (uid != storageOwner ||
          _settings.owner != uid ||
          !_settings.flag('autoCleanup'))
        return;
      final expired = cleanupPlan(
        files,
        now: DateTime.now(),
        limit: _settings.number('cacheLimitMB') * mib,
        days: (room) => _settings.number('retentionDays', room: room),
        active: active,
      );
      if (expired.isNotEmpty) await remove(uid, expired);
      await cache.forgetEvicted(
        files,
        (id) => uid == storageOwner && !active(id),
      );
    } on FileSystemException {
      // The OS may evict temporary files at any time; reconcile on next resume.
    } on HiveError {
      // No index means no safe candidates for eviction.
    } on PlatformException {
      // The app cache directory is unavailable while the device is locked.
    }
  }

  void _changed() => notifyListeners();
}
