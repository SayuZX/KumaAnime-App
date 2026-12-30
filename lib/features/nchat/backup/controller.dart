import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_sign_in/google_sign_in.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;

import '../media/gateway.dart';
import '../media/local_media.dart';
import '../settings/controllers/settings.dart';
import '../settings/storage/downloads.dart' show storageOwner;
import 'account.dart';
import 'archive.dart';
import 'chat_data.dart';
import 'codec.dart';
import 'drive.dart';
import 'export.dart';
import 'policy.dart';
import 'restore.dart';

enum BackupStage {
  idle,
  checking,
  saving,
  verifying,
  chats,
  media,
  saved,
  restored,
}

typedef BackupProgress = ({BackupStage stage, double fraction});

/// One owner and one running Drive operation. No interactive sign-in or
/// authorization is performed from startup, the login hint, or the scheduler.
class ChatBackup extends ChangeNotifier {
  ChatBackup._();
  static final instance = ChatBackup._();
  late final _schedule = BackupScheduler(_scheduled);
  final _google = BackupGoogle();
  final progress = ValueNotifier<BackupProgress>((
    stage: BackupStage.idle,
    fraction: 0,
  ));
  bool _started = false;
  bool _busy = false, _pause = false, _locked = false, _hasKey = false;
  int _epoch = 0;
  String? _owner;
  BackupAccount? _account;
  BackupDrive? _drive;
  BackupPolicy _policy = BackupPolicy();
  List<BackupVersion> _history = const [];
  Object? _failure;
  int? _available, _estimate;
  String? _pending;
  bool _hasData = false;
  String? get owner => _owner;
  BackupAccount? get account => _account;
  BackupPolicy get policy => _policy;
  bool get busy => _busy;
  bool get paused => _pause;
  bool get pending => _pending != null;
  bool get locked => _locked;
  bool get hasKey => _hasKey;
  bool get hasData => _hasData;
  Object? get failure => _failure;
  int? get available => _available;
  int? get estimate => _estimate;
  List<BackupVersion> get history => _history;
  static String _dismissed(String owner) => 'nchat.restore.dismissed.v1:$owner';
  static String _last(String scope) => 'nchat.drive.last:$scope';
  static String _job(String scope) => 'nchat.drive.job:$scope';
  static String _marker(String owner) => 'nchat.drive.hint:$owner';

  void start() {
    if (_started || !BackupAccount.supported || !FirebaseBootstrap.initialized)
      return;
    _started = true;
    FirebaseAuth.instance.userChanges().listen((_) {
      if (_owner != storageOwner) _reset(storageOwner);
      _schedule.tick();
    });
    NChatSettings.instance.addListener(_ready);
    _schedule.start();
  }

  String? _readyOwner;
  void _ready() {
    final current = NChatSettings.instance.owner;
    if (_readyOwner == current) return;
    _readyOwner = current;
    if (current != null) _schedule.tick();
  }

  Future<bool> shouldOfferRestore(String owner) async {
    if (!BackupAccount.supported || owner != storageOwner) return false;
    try {
      final box = await appBox();
      if (box.get(_dismissed(owner)) == true) return false;
      final result = await MediaGateway(owner)
          .call('backupHint')
          .timeout(const Duration(seconds: 5));
      return owner == storageOwner &&
          result['available'] == true &&
          box.get(_dismissed(owner)) != true;
    } on Exception {
      return false;
    } on HiveError {
      return false;
    }
  }

  Future<void> skip(String owner) async {
    if (owner != storageOwner) throw accountChanged;
    try {
      await (await appBox()).put(_dismissed(owner), true);
    } on HiveError {
      throw const BackupFailure(BackupIssue.storage);
    }
  }

  Future<void> _hint(String owner, Box box, bool available) async {
    await box.put(_marker(owner), available);
    try {
      await MediaGateway(owner)
          .call('backupHint', {'available': available})
          .timeout(const Duration(seconds: 5));
      if (box.get(_marker(owner)) == available)
        await box.delete(_marker(owner));
    } on NovaMemberException {
      // Drive is authoritative. An older or offline server can retry the hint
      // without rolling back or relabeling a verified backup as failed.
    } on IOException {
      return;
    } on TimeoutException {
      return;
    }
  }

  void _reset(String? owner) {
    _epoch++;
    _drive?.close();
    _drive = null;
    _owner = owner;
    _account = null;
    _policy = BackupPolicy();
    _busy = _pause = false;
    _clearRemote();
    _pending = null;
    _failure = null;
    _progress(BackupStage.idle);
    notifyListeners();
  }

  void _progress(BackupStage stage, [double fraction = 0]) {
    progress.value = (stage: stage, fraction: fraction.clamp(0.0, 1.0));
  }

  void _guard(String uid, int epoch) {
    if (_owner != uid || storageOwner != uid || _epoch != epoch)
      throw accountChanged;
  }

  Future<void> _run(
    String uid,
    Future<void> Function(int epoch, Box box) work, {
    bool propagate = false,
  }) async {
    if (uid != storageOwner || !BackupAccount.supported) {
      if (propagate) throw accountChanged;
      return;
    }
    if (_owner != uid) _reset(uid);
    if (_busy) {
      if (propagate) throw const BackupFailure(BackupIssue.busy);
      return;
    }
    final epoch = ++_epoch;
    _busy = true;
    _failure = null;
    _progress(BackupStage.checking);
    notifyListeners();
    try {
      final box = await appBox();
      _guard(uid, epoch);
      await work(epoch, box);
    } on Object catch (error) {
      if (_epoch == epoch &&
          !(error is GoogleSignInException &&
              error.code == GoogleSignInExceptionCode.canceled)) {
        if (error is BackupFailure && error.issue == BackupIssue.locked)
          _locked = true;
        _failure = error;
        final account = _account;
        if (account != null &&
            _drive?.googleId == account.id &&
            (error is BackupFailure && error.issue == BackupIssue.auth ||
                error is GoogleSignInException &&
                    error.code == GoogleSignInExceptionCode.userMismatch)) {
          await _suspend(account, epoch);
        }
      }
      if (propagate) rethrow;
    } finally {
      if (_epoch == epoch) {
        _drive?.close();
        _drive = null;
        _busy = false;
        if (progress.value.stage != BackupStage.saved &&
            progress.value.stage != BackupStage.restored) {
          _progress(BackupStage.idle);
        }
        notifyListeners();
      }
    }
  }

  Future<void> _suspend(BackupAccount account, int epoch) async {
    _clearRemote();
    try {
      final revoked = await account.suspend();
      if (epoch != _epoch) return;
      _account = revoked;
      await (await LocalMedia.open(account.owner)).syncBackups(const {});
      final hasKey = await revoked.recovery() != null;
      if (epoch == _epoch) _hasKey = hasKey;
    } on BackupFailure catch (failure) {
      if (epoch == _epoch) _failure = failure;
    } on PlatformException {
      if (epoch == _epoch) _failure = const BackupFailure(BackupIssue.storage);
    } on HiveError {
      if (epoch == _epoch) _failure = const BackupFailure(BackupIssue.storage);
    } on IOException {
      if (epoch == _epoch) _failure = const BackupFailure(BackupIssue.storage);
    }
  }

  void _clearRemote() {
    _history = const [];
    _available = _estimate = null;
    _locked = _hasKey = _hasData = false;
  }

  Future<void> _load(String owner, int epoch, Box box) async {
    final policy = await BackupPolicy.read(owner);
    final account = await BackupAccount.read(owner);
    final pending = account == null ? null : box.get(_job(account.scope));
    final revokedKey = account != null && account.needsConsent &&
        await account.recovery() != null;
    _guard(owner, epoch);
    if (_account?.id != account?.id || account?.needsConsent == true) {
      _clearRemote();
    }
    _account = account;
    if (account?.needsConsent == true) _hasKey = revokedKey;
    _policy = policy;
    _pending = pending is Map && pending['target'] is String
        ? pending['target'] as String
        : null;
    _pause = pending is Map && pending['paused'] == true;
  }

  BackupDrive _client(BackupAccount account, int epoch, {bool upload = false}) {
    final uid = account.owner;
    _guard(uid, epoch);
    return _drive = _google.drive(
      account,
      guard: () => _guard(uid, epoch),
      check: () async {
        if (!upload) return;
        if (_pause) throw const BackupFailure(BackupIssue.paused);
        await _policy.check();
        if (_pause) throw const BackupFailure(BackupIssue.paused);
      },
    );
  }

  Future<BackupArchive> _open(
    BackupDrive client,
    BackupKey key, {
    List<DriveFile>? files,
    int? quota,
  }) async {
    final archive = await BackupArchive.open(
      client,
      key,
      files: files,
      quota: quota,
    );
    await client.check();
    _history = archive.versions;
    _hasData = archive.hasData;
    _locked = false;
    _available = archive.available;
    if (archive.damaged > 0) _failure = invalidBackup;
    return archive;
  }

  Future<void> _refresh(
    String uid,
    int epoch,
    Box box, {
    String? recovery,
    ({BackupDrive drive, List<DriveFile> files})? linked,
  }) async {
    final account = _account;
    if (account == null) return;
    if (account.needsConsent) throw disconnected;
    final drive = linked?.drive ?? _client(account, epoch);
    if (drive.googleId != account.id) throw accountChanged;
    final files = linked?.files ?? await drive.list();
    final quota = await drive.available();
    final secret = recovery ?? await account.recovery();
    _guard(uid, epoch);
    _hasData = files.isNotEmpty;
    _hasKey = secret != null;
    _available = quota;
    _locked =
        secret == null && files.any((f) => f.name == '${account.scope}.v');
    _history = const [];
    if (_locked || files.isEmpty)
      await (await LocalMedia.open(uid)).syncBackups(const {});
    if (_locked) return;
    if (secret != null) {
      final key = await BackupKey.unlock(account.scope, secret);
      try {
        final archive = await _open(drive, key, files: files, quota: quota);
        if (recovery != null) await account.remember(recovery);
        await (await LocalMedia.open(uid)).syncBackups(archive.backedUp);
        _guard(uid, epoch);
        if (archive.versions.isNotEmpty)
          await box.put(
            _last(account.scope),
            archive.versions.first.date.millisecondsSinceEpoch,
          );
      } finally {
        key.destroy();
      }
    }
    final local = await BackupInventory.load(
      BackupChats(uid, drive.check),
      _policy,
    );
    _guard(uid, epoch);
    _estimate = local.estimate;
  }

  Future<void> refresh(String uid) => _run(uid, (epoch, box) async {
    await _load(uid, epoch, box);
    await _refresh(uid, epoch, box);
  });

  Future<void> connect(String uid) => _run(uid, (epoch, box) async {
    await _load(uid, epoch, box);
    final old = _account;
    final selected = await _google.connect(
      uid,
      switching: old != null,
      guard: () => _guard(uid, epoch),
    );
    // An OAuth token alone does not prove access to the appDataFolder.
    final drive = _client(selected, epoch);
    final files = await drive.list();
    await drive.check();
    if (old?.id != selected.id) {
      // Consent to Drive does not transfer a previous destination's scheduled
      // uploads or authorize resuming an old restore on a new account.
      await _policy.stopAutomatic(uid);
      await box.deleteAll([
        if (old != null) _job(old.scope),
        _job(selected.scope),
      ]);
      await (await LocalMedia.open(uid)).syncBackups(const {});
    }
    await drive.check();
    await selected.save();
    await _load(uid, epoch, box);
    await _refresh(uid, epoch, box, linked: (drive: drive, files: files));
  });

  Future<void> disconnect(String uid) => _run(uid, (epoch, box) async {
    final account = _account;
    if (account == null) return;
    await account.disconnect();
    await _policy.stopAutomatic(uid);
    await box.delete(_job(account.scope));
    await (await LocalMedia.open(uid)).syncBackups(const {});
    _guard(uid, epoch);
    _reset(uid);
  });

  Future<void> unlock(String uid, String recovery) =>
      _run(uid, (epoch, box) async {
        await _refresh(uid, epoch, box, recovery: recovery.trim());
      });

  Future<void> configure(String uid, BackupPolicy policy) =>
      _run(uid, (epoch, box) async {
        await policy.save(uid);
        _guard(uid, epoch);
        _policy = policy;
        if (policy.frequency == BackupFrequency.never &&
            _pending == 'backup' &&
            _account != null) {
          await box.delete(_job(_account!.scope));
          _guard(uid, epoch);
          _pending = null;
          _pause = false;
        }
        final inventory = await BackupInventory.load(
          BackupChats(uid, () async => _guard(uid, epoch)),
          policy,
        );
        _guard(uid, epoch);
        _estimate = inventory.estimate;
      });

  Future<void> _scheduled() async {
    final uid = storageOwner;
    if (uid == null || uid != NChatSettings.instance.owner || _busy) return;
    final epoch = _epoch;
    try {
      final box = await appBox();
      if (box.get(_marker(uid)) case bool available)
        await _hint(uid, box, available);
      final account = await BackupAccount.read(uid);
      if (account == null ||
          account.needsConsent ||
          storageOwner != uid ||
          epoch != _epoch) return;
      final job = box.get(_job(account.scope));
      final policy = await BackupPolicy.read(uid);
      if (job != null && !policy.canResume(job)) return;
      final last = box.get(_last(account.scope)) as int?;
      if (job == null &&
          !policy.due(
            last == null ? null : DateTime.fromMillisecondsSinceEpoch(last),
            DateTime.now(),
          ))
        return;
      if (job == null && await account.recovery() == null) return;
      if (uid != storageOwner ||
          uid != NChatSettings.instance.owner ||
          epoch != _epoch) return;
      await transfer(uid, target: job is Map ? job['target'] : null);
    } on Exception {
      // No interactive errors on startup. The backup page retries reads and
      // shows the result. A failed policy check never affects chat startup.
    } on HiveError {
      return;
    }
  }

  Future<void> pause(String uid) async {
    final account = _account;
    if (uid != storageOwner || account == null || _pending != 'backup') return;
    final epoch = _epoch;
    _pause = true;
    notifyListeners();
    final box = await appBox();
    if (epoch == _epoch && _pending == 'backup' && uid == storageOwner)
      await box.put(_job(account.scope), {'target': 'backup', 'paused': true});
  }

  Future<void> resume(String uid) => transfer(uid, target: _pending);
  Future<void> restoreMedia(String owner, String id) =>
      transfer(owner, only: id);

  Future<void> transfer(
    String uid, {
    String? target,
    String? only,
  }) => _run(uid, (epoch, box) async {
    await _load(uid, epoch, box);
    final account = _account;
    if (account == null || account.needsConsent) throw disconnected;
    final secret = await account.recovery();
    if (secret == null) throw const BackupFailure(BackupIssue.locked);
    _guard(uid, epoch);
    final upload = only == null && (target == null || target == 'backup');
    if (upload && _policy.frequency == BackupFrequency.never)
      throw const BackupFailure(BackupIssue.paused);
    if (only == null) {
      _pending = target ?? 'backup';
      _pause = false;
      await box.put(_job(account.scope), {'target': _pending, 'paused': false});
      _guard(uid, epoch);
      notifyListeners();
    }
    final drive = _client(account, epoch, upload: upload);
    final chats = BackupChats(uid, drive.check);
    final key = await BackupKey.unlock(account.scope, secret);
    try {
      final archive = await _open(drive, key);
      void report(BackupStage stage, [double value = 0]) {
        _guard(uid, epoch);
        _progress(stage, value);
      }
      if (upload) {
        _progress(BackupStage.saving);
        final inventory = await BackupInventory.load(chats, _policy);
        final items = await BackupExport(
          archive,
          _policy,
          chats,
          inventory,
          (value) => report(BackupStage.saving, value),
        ).collect();
        report(BackupStage.verifying);
        final version = await archive.commit(items);
        _guard(uid, epoch);
        await box.put(
          _last(account.scope),
          version.date.millisecondsSinceEpoch,
        );
        _guard(uid, epoch);
        _available = archive.available;
        _hasData = true;
        await inventory.vault.syncBackups(archive.backedUp);
        report(BackupStage.saved, 1);
      } else {
        final version = archive.versions
            .where(
              (v) => only != null
                  ? v.items.any(
                      (item) =>
                          item.kind == BackupKind.attachment && item.id == only,
                    )
                  : v.head.id == target,
            )
            .firstOrNull;
        if (version == null) throw const BackupFailure(BackupIssue.missing);
        _progress(BackupStage.chats);
        final restore = BackupRestore(
          archive,
          chats,
          (media, value) =>
              report(media ? BackupStage.media : BackupStage.chats, value),
        );
        await BackupRestore.clean(uid);
        await restore.restore(version, only: only);
        _guard(uid, epoch);
        await (await LocalMedia.open(uid)).syncBackups(archive.backedUp);
        _guard(uid, epoch);
        if (restore.skipped)
          _failure = const BackupFailure(BackupIssue.missing);
        _progress(BackupStage.restored, 1);
      }
      if (only == null) {
        await box.delete(_job(account.scope));
        await box.put(_dismissed(uid), true);
        _guard(uid, epoch);
        _pending = null;
        _pause = false;
        await _hint(uid, box, true);
      }
    } finally {
      key.destroy();
    }
  }, propagate: only != null);

  Future<void> remove(String uid, {BackupVersion? version}) =>
      _run(uid, (epoch, box) async {
        final account = _account;
        if (account == null) throw disconnected;
        final drive = _client(account, epoch);
        if (version == null) {
          await BackupArchive.deleteAll(drive);
          await account.forget();
          await box.delete(_last(account.scope));
          await box.delete(_job(account.scope));
          _guard(uid, epoch);
          _history = const [];
          _hasData = _hasKey = _locked = _pause = false;
          _pending = null;
          await (await LocalMedia.open(uid)).syncBackups(const {});
        } else {
          final secret = await account.recovery();
          if (secret == null) throw const BackupFailure(BackupIssue.locked);
          final key = await BackupKey.unlock(account.scope, secret);
          try {
            final archive = await _open(drive, key);
            final selected = archive.versions
                .where((v) => v.head.id == version.head.id)
                .firstOrNull;
            if (selected == null) throw invalidBackup;
            await archive.remove(selected);
            _guard(uid, epoch);
            _hasData = archive.hasData;
            if (_pending == version.head.id) {
              await box.delete(_job(account.scope));
              _guard(uid, epoch);
              _pending = null;
            }
            if (archive.versions.isEmpty) {
              await box.delete(_last(account.scope));
            } else {
              await box.put(
                _last(account.scope),
                archive.versions.first.date.millisecondsSinceEpoch,
              );
            }
            await (await LocalMedia.open(uid)).syncBackups(archive.backedUp);
          } finally {
            key.destroy();
          }
        }
        final available = await drive.available();
        _guard(uid, epoch);
        _available = available;
        if (!_hasData) await _hint(uid, box, false);
      });
}
