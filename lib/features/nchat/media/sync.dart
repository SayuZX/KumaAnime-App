import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

import 'coordinator.dart';
import 'gateway.dart';
import 'local_media.dart';
import 'reference.dart';
import 'services/view_once.dart';

typedef ResendPrompt = Future<bool> Function(
  String owner,
  String room,
  MediaEntry item,
);

/// Notifications can wake this queue, but cannot mark media as delivered.
/// Start one poller for the current identity; stop on suspension or sign-out.
final class MediaSync {
  MediaSync._();
  static final instance = MediaSync._();
  String? _owner;
  Timer? _timer;
  int _generation = 0;
  int _failures = 0;
  int? _running;
  bool _started = false;
  bool _foreground = true;
  final _pending = <String>{};
  final _declined = <String>{};
  final _retry = <String, DateTime>{};
  final _attempts = <String, int>{};
  DateTime? _lastReconcile;
  NChatNetwork? _network;
  ResendPrompt? onResend;
  void Function()? onReconnect;

  void bind(String? owner) {
    if (!_started || owner != _owner) unawaited(resetViewOnce());
    if (!_started) {
      _started = true;
      NChatUsage.instance.addListener(_connectivity);
      NChatSettings.instance.addListener(wake);
    }
    if (owner != _owner) {
      _generation++;
      _timer?.cancel();
      _owner = owner;
      _foreground = !NChatUsage.instance.background;
      _network = NChatUsage.instance.network;
      _lastReconcile = null;
      _pending.clear();
      _declined.clear();
      _attempts.clear();
      _retry.clear();
      _failures = 0;
      MediaCoordinator.instance.reset();
    }
    wake();
  }

  void _connectivity() {
    final usage = NChatUsage.instance;
    final changed = _network != usage.network;
    final resumed = !usage.background && !_foreground;
    _foreground = !usage.background;
    _network = usage.network;
    if (!_foreground) {
      _timer?.cancel();
      return;
    }
    if (changed || resumed) {
      _retry.clear();
      _lastReconcile = null;
      onReconnect?.call();
      wake();
    }
  }

  bool _valid(int revision) =>
      _owner != null &&
      revision == _generation &&
      _owner == storageOwner &&
      _foreground;
  void wake() {
    if (!_valid(_generation) || _running == _generation) return;
    _timer?.cancel();
    _timer = Timer(Duration.zero, () => _poll(_generation));
  }

  Future<void> _poll(int revision) async {
    if (!_valid(revision) || _running == revision) return;
    final owner = _owner!;
    _running = revision;
    try {
      final api = MediaGateway(owner);
      final pending = await api.call('pending');
      if (!_valid(revision)) return;
      final now = DateTime.now();
      _failures = 0;
      _retry.removeWhere((_, time) => time.isBefore(now));
      final offers = (pending['offers'] as List? ?? const [])
          .cast<Map<String, dynamic>>();
      _declined.retainAll(offers.map((e) => e['id'] as String));
      for (final row in offers) {
        if (_pending.length >= 4) break;
        _schedule(revision, row, direct: true);
      }
      if (_lastReconcile == null ||
          now.difference(_lastReconcile!) >= const Duration(minutes: 1)) {
        _lastReconcile = now;
        await MediaCoordinator.instance.reconcile(owner);
      }
      if (!_valid(revision)) return;
      for (final row
          in (pending['items'] as List? ?? const [])
              .cast<Map<String, dynamic>>()) {
        if (_pending.length >= 4) break;
        _schedule(revision, row, direct: false);
      }
      if (onResend != null) {
        for (final row
            in (pending['resends'] as List? ?? const [])
                .cast<Map<String, dynamic>>()) {
          final key = 'resend:${row['id']}:${row['requester']}';
          if (_pending.contains(key) || _retry.containsKey(key)) continue;
          _pending.add(key);
          unawaited(_resend(revision, api, row, key));
          break;
        }
      }
    } on NovaMemberException catch (error) {
      if (_valid(revision))
        _failures =
            error.code == 'permission-denied' || error.code == 'not-found'
            ? 6
            : math.min(6, _failures + 1);
    } on Exception catch (error) {
      if (_valid(revision)) _failures = math.min(6, _failures + 1);
      Logs.messages.log('Media sync: ${error.runtimeType}');
    } on HiveError {
      if (_valid(revision)) _failures = 5;
    } finally {
      if (_running == revision) _running = null;
      if (_valid(revision)) {
        final delay = _failures == 0 ? 3 : math.min(180, 3 << _failures);
        _timer = Timer(Duration(seconds: delay), () => _poll(revision));
      }
    }
  }

  void _schedule(
    int revision,
    Map<String, dynamic> row, {
    required bool direct,
  }) {
    final id = row['id'] as String;
    if (row['viewOnce'] == true ||
        !_valid(revision) ||
        _retry.containsKey(id) ||
        _declined.contains(id) && direct ||
        !_pending.add(id))
      return;
    final room = row['room'] as String;
    final message = ChatMessage.fromMap({
      ...row,
      'mediaUrl': mediaReference(id),
      'senderId': row['sender'],
      'fileSize': row['size'],
    }, row['messageId'] as String);
    if (direct) message.extras['state'] = 'direct';
    unawaited(_attempt(revision, id, room, message, direct));
  }

  void _backoff(String id) {
    if (_attempts.length >= 256) _attempts.remove(_attempts.keys.first);
    final n = _attempts.update(
      id,
      (value) => math.min(6, value + 1),
      ifAbsent: () => 1,
    );
    _retry[id] = DateTime.now().add(Duration(seconds: 1 << n));
  }

  Future<void> _attempt(
    int revision,
    String id,
    String room,
    ChatMessage message,
    bool direct,
  ) async {
    try {
      final manager = NChatDownloads.instance;
      final task = manager.task(room, message);
      if (await task.cached != null || !_valid(revision)) return;
      if (NChatUsage.instance.network == NChatNetwork.unknown)
        await NChatUsage.instance.refreshNetwork();
      if (!_valid(revision)) return;
      if (!task.autoReceiveAllowed) {
        if (direct && _declined.add(id)) {
          await MediaGateway(_owner!).call('signal', {
            'id': id,
            'signal': {'type': 'decline'},
          });
        }
        return;
      }
      final result = await task.resumePending(direct: direct);
      if (!_valid(revision)) return;
      if (result == null) {
        _backoff(id);
      } else {
        _attempts.remove(id);
        if (direct) _lastReconcile = null;
      }
    } on Exception catch (error) {
      if (_valid(revision)) _backoff(id);
      Logs.messages.log('Media receive: ${error.runtimeType}');
    } finally {
      if (revision == _generation) _pending.remove(id);
    }
  }

  Future<void> _resend(
    int revision,
    MediaGateway api,
    Map<String, dynamic> row,
    String key,
  ) async {
    try {
      final room = row['room'] as String;
      final vault = await LocalMedia.open(api.owner);
      final entry = await vault.entry(row['id'] as String);
      if (!_valid(revision) ||
          entry == null ||
          entry.metadata['viewOnce'] == true ||
          entry.room != room ||
          !entry.sent ||
          entry.messageId.isEmpty)
        return;
      if (!_valid(revision) || !await onResend!(api.owner, room, entry)) return;
      if (_valid(revision))
        await api.call('resendDone', {
          'id': row['id'],
          'requester': row['requester'],
        });
    } on NovaMemberException catch (error) {
      Logs.messages.log('Media resend: ${error.code}');
    } on FileSystemException {
      Logs.messages.log('Resend source unavailable');
    } on PlatformException {
      Logs.messages.log('Resend storage unavailable');
    } finally {
      if (revision == _generation) {
        _pending.remove(key);
        _retry[key] = DateTime.now().add(const Duration(hours: 1));
      }
    }
  }
}
