import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/features/nchat/media/coordinator.dart';
import 'package:kumaanime/features/nchat/media/editor/review_item.dart' show releaseReviewFile;
import 'package:kumaanime/features/nchat/media/local_media.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/media/services/once_workspace.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:path_provider/path_provider.dart';

typedef _Scope = ({String owner, String room});

/// A room owns a persistent FIFO. The client ID binds every encrypted chunk,
/// attachment and message retry, including a lost publication response.
class RoomDelivery {
  RoomDelivery._();
  static final instance = RoomDelivery._();
  final _chat = ChatService.instance;
  final _boxes = <_Scope, RoomOutbox>{};
  final _busy = <_Scope>{};
  final _retry = <_Scope, Timer>{};
  final _attempt = <_Scope, int>{};
  String? _restored;

  bool restored(String owner) => _restored == owner;
  String? get _owner => _chat.uid ?? SupportChatService.instance.uid;
  bool _owns(_Scope scope) =>
      scope.owner ==
      (scope.room.startsWith('support_')
          ? SupportChatService.instance.uid
          : _chat.uid);

  Future<Box<dynamic>> _storage() => Hive.openBox<dynamic>('nchat_outbox_v1');

  Future<void>? _privateRecovery;
  Future<void> _recoverPrivate(Box store) =>
      _privateRecovery ??= _sweepPrivate(store);

  Future<void> _sweepPrivate(Box store) async {
    try {
      await OnceWorkspace.recoverOutbox(
        await getApplicationSupportDirectory(),
        store.values.whereType<Map>(),
      );
    } on Exception catch (error) {
      Logs.messages.log('Private outbox cleanup: ${error.runtimeType}');
    } on HiveError {
      Logs.messages.log('Private outbox unavailable');
    }
  }

  RoomOutbox box(String owner, String room) =>
      _boxes.putIfAbsent((owner: owner, room: room), RoomOutbox.new);

  Future<void> resume() async {
    final owner = _owner;
    for (final key in _boxes.keys.toList()) {
      if (key.owner == owner) continue;
      _retry.remove(key)?.cancel();
      _attempt.remove(key);
      for (final item in _boxes.remove(key)!.snapshot) {
        item.cancellation?.complete();
        item.cancellation = null;
      }
    }
    if (owner == null || owner.isEmpty) {
      _restored = null;
      return;
    }
    if (_restored != owner) {
      _restored = null;
      try {
        final store = await _storage();
        unawaited(_recoverPrivate(store));
        if (owner != _owner) return;
        if (_restored != owner) {
          for (final row in store.values.whereType<Map>()) {
            if ((row['body'] as Map)['senderId'] != owner) continue;
            final restored = PendingText.fromMap(row)..saving = false;
            if (restored.paused) restored.phase.value = TransferPhase.paused;
            box(owner, row['room'] as String).stage(restored);
          }
          final protected = {
            for (final entry in _boxes.entries.where(
              (e) => e.key.owner == owner,
            ))
              for (final item in entry.value.snapshot)
                if (item.localPath.isNotEmpty)
                  attachmentId(owner, entry.key.room, item.message.id),
          };
          if (owner == _chat.uid) unawaited(_sweep(owner, protected));
          _restored = owner;
        }
      } on HiveError catch (error) {
        Logs.messages.log('Outbox unavailable: ${error.runtimeType}');
        return;
      } on FileSystemException catch (error) {
        Logs.messages.log('Outbox storage unavailable: ${error.runtimeType}');
        return;
      }
    }
    for (final scope in _boxes.keys.where((k) => k.owner == owner).toList()) {
      _retry.remove(scope)?.cancel();
      unawaited(_drain(scope));
    }
  }

  Future<void> _sweep(String owner, Set<String> protected) async {
    try {
      final vault = await LocalMedia.open(owner);
      if (_chat.uid == owner) await vault.sweepStaging(protectedIds: protected);
    } on FileSystemException {
      Logs.messages.log('Private media storage unavailable');
    } on HiveError {
      Logs.messages.log('Private media index unavailable');
    } on PlatformException {
      Logs.messages.log('Private media directory unavailable');
    } on MissingPluginException {
      Logs.messages.log('Private media directory unavailable');
    }
  }

  void detach(String owner, String room) {
    final key = (owner: owner, room: room);
    final outbox = _boxes[key];
    if (outbox == null || outbox.observed) return;
    for (final item in outbox.snapshot) {
      if (item.serverId != null) outbox.discard(item);
    }
    if (outbox.length == 0) {
      _boxes.remove(key);
      _retry.remove(key)?.cancel();
      _attempt.remove(key);
    }
  }

  Future<bool> enqueue(String room, PendingText item) async {
    final owner = item.message.senderId;
    final scope = (owner: owner, room: room);
    if (!_owns(scope)) return false;
    final queue = box(owner, room);
    queue.stage(item);
    try {
      final store = await _storage();
      if (item.localPath.isNotEmpty) {
        final root = await getApplicationSupportDirectory();
        final id = attachmentId(owner, room, item.message.id);
        final once = item.message.extras['viewOnce'] == true;
        final parent = once ? OnceWorkspace.outbox : 'nchat_outbox';
        if (once) {
          await _recoverPrivate(store);
          if (Platform.isIOS) {
            const channel = MethodChannel('kumaanime.app/nchat_device');
            await channel.invokeMethod<void>('privateOutbox');
          }
        }
        final dir = await Directory('${root.path}/$parent/$id')
            .create(recursive: true);
        if (await FileSystemEntity.isLink(dir.path) ||
            await FileSystemEntity.isLink(dir.parent.path))
          throw const FileSystemException('Invalid outbox directory');
        final suffix =
            RegExp(r'\.[a-zA-Z0-9]{1,10}$')
                .firstMatch(item.localPath)
                ?.group(0) ??
            '';
        final path = '${dir.path}/source$suffix';
        if (item.localPath != path) {
          final source = item.localPath;
          final tmp = File('$path.partial');
          if (await FileSystemEntity.isLink(tmp.path) ||
              await FileSystemEntity.isLink(path))
            throw const FileSystemException('Invalid outbox path');
          try {
            await File(source).openRead().pipe(tmp.openWrite());
            await tmp.rename(path);
            item.localPath = path;
            await releaseReviewFile(source);
          } finally {
            if (await tmp.exists()) await tmp.delete();
          }
        }
      }
      await store.put(item.message.id, item.toMap(room));
      if (item.localPath.isNotEmpty) await store.flush();
      item.saving = false;
      if (!identical(queue, _boxes[scope])) {
        if (_owns(scope)) {
          _restored = null;
          unawaited(resume());
        }
        return true;
      }
      queue.changed(item);
      unawaited(_drain(scope));
      return true;
    } on HiveError catch (error) {
      Logs.messages.log('Outbox persistence failed: ${error.runtimeType}');
    } on Exception catch (error) {
      Logs.messages.log('Outbox write failed: ${error.runtimeType}');
    }
    item.saving = false;
    item.failed = true;
    item.error = 'storage';
    queue.changed(item);
    unawaited(_drain(scope));
    return false;
  }

  Future<void> pause(String room, PendingText item) async {
    final owner = item.message.senderId;
    final queue = _boxes[(owner: owner, room: room)];
    if (owner != _chat.uid ||
        queue == null ||
        !queue.contains(item) ||
        item.submitting ||
        item.saving ||
        item.serverId != null ||
        item.paused)
      return;
    item.paused = true;
    item.cancellation?.complete();
    item.cancellation = null;
    item.phase.value = TransferPhase.paused;
    item.waiting = false;
    item.saving = true;
    try {
      await (await _storage()).put(item.message.id, item.toMap(room));
    } on HiveError {
      item.failed = true;
      item.error = 'storage';
    } on FileSystemException {
      item.failed = true;
      item.error = 'storage';
    } finally {
      item.saving = false;
      queue.changed(item);
    }
  }

  Future<void> retry(String room, PendingText item) async {
    final scope = (owner: item.message.senderId, room: room);
    if (!_owns(scope) ||
        _boxes[scope]?.contains(item) != true ||
        item.submitting ||
        item.saving)
      return;
    final failedWrite = item.error == 'storage';
    final previousFailure = item.failed || item.paused;
    item.paused = false;
    item.phase.value = TransferPhase.queued;
    item.failed = false;
    item.waiting = false;
    item.error = null;
    _retry.remove(scope)?.cancel();
    if (failedWrite) {
      item.saving = true;
      await enqueue(room, item);
      return;
    }
    if (previousFailure) {
      item.saving = true;
      try {
        await (await _storage()).put(item.message.id, item.toMap(room));
      } on HiveError {
        item.failed = true;
        item.error = 'storage';
      } on FileSystemException {
        item.failed = true;
        item.error = 'storage';
      } finally {
        item.saving = false;
      }
    }
    _boxes[scope]?.changed(item);
    await _drain(scope);
  }

  Future<void> discard(String room, PendingText item) async {
    if (item.submitting || item.saving) return;
    final scope = (owner: item.message.senderId, room: room);
    final queue = _boxes[scope];
    if (queue == null || !queue.contains(item)) return;
    item.cancellation?.complete();
    item.cancellation = null;
    item.phase.value = TransferPhase.cancelled;
    queue.discard(item);
    if (item.localPath.isNotEmpty) await releaseReviewFile(item.localPath);
    if (item.localPath.isNotEmpty && item.uploaded.isEmpty) {
      try {
        await MediaCoordinator.instance.discard(
          scope.owner,
          room,
          item.message.id,
        );
      } on NovaMemberException catch (error) {
        Logs.messages.log('Media cancellation pending: ${error.code}');
      }
    }
    await _forget(item, room);
    if (queue.length == 0) _retry.remove(scope)?.cancel();
    unawaited(_drain(scope));
  }

  void acknowledge(RoomOutbox queue, List<ChatMessage> rows) {
    final matched = queue.acknowledge(rows);
    if (matched.isEmpty) return;
    final scope = _boxes.entries
        .where((e) => identical(e.value, queue))
        .firstOrNull
        ?.key;
    for (final item in matched) {
      if (item.serverId != null) continue;
      if (item.localPath.isEmpty || item.uploaded.isNotEmpty) {
        unawaited(_forget(item, scope?.room));
        continue;
      }
      if (scope == null) continue;
      final id = attachmentId(scope.owner, scope.room, item.message.id);
      final row = rows
          .where(
            (r) =>
                r.senderId == scope.owner &&
                r.extras['clientMessageId'] == item.message.id &&
                mediaIdOf(r.mediaUrl) == id,
          )
          .firstOrNull;
      if (row != null) unawaited(_published(scope, item, id, row.id));
    }
  }

  Future<void> _published(
    _Scope scope,
    PendingText item,
    String id,
    String messageId,
  ) async {
    try {
      final vault = await LocalMedia.open(scope.owner);
      await vault.published(id, messageId);
      if (item.serverId != null) return;
      item.serverId = messageId;
      await _forget(item, scope.room);
      await vault.clearStaging(id);
    } on HiveError {
      Logs.messages.log('Outbox acknowledgement pending');
    } on FileSystemException {
      Logs.messages.log('Outbox acknowledgement pending');
    } on PlatformException {
      Logs.messages.log('Outbox acknowledgement pending');
    }
  }

  Future<void> _forget(PendingText item, String? room) async {
    try {
      final store = await _storage();
      await store.delete(item.message.id);
      if (item.localPath.isNotEmpty) {
        final file = File(item.localPath);
        final root = await getApplicationSupportDirectory();
        final once = item.message.extras['viewOnce'] == true;
        final name = once ? OnceWorkspace.outbox : 'nchat_outbox';
        final parent = '${root.path}/$name';
        final legacy =
            !once &&
            file.parent.path == parent &&
            file.uri.pathSegments.last.startsWith(item.message.id);
        final scoped =
            room != null &&
            file.parent.path ==
                '$parent/${attachmentId(item.message.senderId, room, item.message.id)}' &&
            RegExp(r'^source(?:\.[A-Za-z0-9]{1,10})?$')
                .hasMatch(file.uri.pathSegments.last);
        if ((legacy || scoped) &&
            !await FileSystemEntity.isLink(parent) &&
            !await FileSystemEntity.isLink(file.parent.path) &&
            await file.exists()) {
          await file.delete();
          if (scoped) await file.parent.delete();
        }
      }
    } on HiveError catch (error) {
      Logs.messages.log('Outbox removal failed: ${error.runtimeType}');
    } on Exception catch (error) {
      Logs.messages.log('Outbox cleanup failed: ${error.runtimeType}');
    }
  }

  Future<void> _clearPrivatePlan(_Scope scope, PendingText item) async {
    try {
      final store = await _storage();
      if (store.containsKey(item.message.id)) return;
      final vault = await LocalMedia.open(scope.owner);
      await vault.clearStaging(attachmentId(scope.owner, scope.room, item.message.id));
    } on Exception catch (error) {
      Logs.messages.log('Private plan cleanup: ${error.runtimeType}');
    } on HiveError {
      Logs.messages.log('Private plan cleanup failed');
    }
  }

  Future<void> _drain(_Scope scope) async {
    final queue = _boxes[scope];
    if (queue == null || _retry.containsKey(scope) || !_busy.add(scope)) return;
    bool active() => _owns(scope) && identical(queue, _boxes[scope]);
    try {
      while (active()) {
        final item = queue.snapshot.reversed
            .where((i) => !i.failed && !i.paused && i.serverId == null)
            .firstOrNull;
        if (item == null || item.saving) break;
        item.waiting = false;
        try {
          if (!active() || !queue.contains(item)) continue;
          if (item.reply?.isExpired == true)
            throw const NovaMemberException(
              'failed-precondition',
              'message_removed',
            );
          String? id;
          if (item.localPath.isNotEmpty && item.uploaded.isEmpty) {
            final cancel = item.cancellation = Completer<void>();
            item.progress.value = null;
            queue.changed(item);
            id = await MediaCoordinator.instance.send(
              room: scope.room,
              message: item.message,
              source: File(item.localPath),
              original: item.original,
              active: () => active() && !cancel.isCompleted && !item.paused,
              phase: (value) {
                if (cancel.isCompleted) return;
                item.phase.value = value;
                item.progress.value = null;
                if (value == TransferPhase.queued) {
                  item.submitting = true;
                  queue.changed(item);
                }
              },
              progress: (value) {
                if (!cancel.isCompleted) item.progress.value = value;
              },
            );
          } else {
            item.submitting = true;
            queue.changed(item);
            id = await _submit(scope.room, item);
          }
          if (id == null || id.isEmpty)
            throw const NovaMemberException('invalid-argument', 'empty');
          final acknowledged = item.serverId != null;
          item.serverId = id;
          _attempt.remove(scope);
          if (!acknowledged) await _forget(item, scope.room);
          if (item.message.extras['viewOnce'] == true) {
            await _clearPrivatePlan(scope, item);
          }
          if (!queue.observed) queue.discard(item);
          if (item.bot && active()) {
            unawaited(_botCommand(scope.room, id));
          }
        } on HiveError catch (error) {
          item.error = 'storage';
          item.failed = true;
          Logs.messages.log('Outbox write failed: ${error.runtimeType}');
        } on Exception catch (error) {
          if (!active() || !queue.contains(item) || item.paused) continue;
          if (error is NovaMemberException &&
              error.code == 'cancelled' &&
              item.cancellation?.isCompleted == true)
            continue;
          item.error = error is NovaMemberException
              ? error.message
              : error is SupportChatException
              ? error.message
              : error is FileSystemException
              ? 'storage'
              : null;
          item.waiting =
              transient(error) ||
              error is NovaMemberException &&
                  error.code == 'resource-exhausted' &&
                  error.message != 'storage' &&
                  error.message != 'message_rate';
          item.failed = !item.waiting;
          item.phase.value = item.waiting
              ? TransferPhase.queued
              : TransferPhase.failed;
          if (item.waiting) {
            final attempt = _attempt.update(
              scope,
              (n) => math.min(6, n + 1),
              ifAbsent: () => 1,
            );
            _retry[scope] = Timer(Duration(seconds: 1 << attempt), () {
              _retry.remove(scope);
              unawaited(_drain(scope));
            });
            break;
          }
          try {
            await (await _storage()).put(
              item.message.id,
              item.toMap(scope.room),
            );
          } on HiveError catch (failure) {
            Logs.messages.log('Outbox storage failed: ${failure.runtimeType}');
          } on Exception catch (failure) {
            Logs.messages.log(
              'Outbox checkpoint failed: ${failure.runtimeType}',
            );
          }
        } finally {
          item.cancellation = null;
          item.submitting = false;
          queue.changed(item);
        }
      }
    } finally {
      _busy.remove(scope);
      if (!identical(queue, _boxes[scope])) {
        if (_owns(scope)) unawaited(_drain(scope));
      } else if (queue.length == 0 && !queue.observed) {
        _boxes.remove(scope);
        _attempt.remove(scope);
      }
    }
  }

  static bool transient(Object error) =>
      error is SocketException ||
      error is TimeoutException ||
      error is HttpException ||
      const {
        'unavailable',
        'deadline-exceeded',
        'aborted',
        'internal',
        'unauthenticated',
      }.contains(switch (error) {
        NovaMemberException(:final code) ||
        SupportChatException(:final code) => code,
        _ => null,
      });

  Future<void> _botCommand(String room, String id) async {
    try {
      await VerifiedClaimService.instance.botCommand(room, id);
    } on Exception catch (error) {
      Logs.messages.log('Bot command failed: ${error.runtimeType}');
    }
  }

  Future<String?> _submit(String room, PendingText item) {
    final body = item.message;
    if (body.extras['viewOnce'] == true || body.extras['mediaForward'] != null) {
      throw const NovaMemberException('failed-precondition', 'invalid_media');
    }
    final url = item.uploaded.isEmpty ? body.mediaUrl : item.uploaded;
    if (room.startsWith('support_') && body.type == MessageType.sticker) {
      return SupportChatService.instance.sendText(
        room,
        clientMessageId: body.id,
        text: '',
        type: body.type,
        stickerId: url,
      );
    }
    return switch (body.type) {
      MessageType.text when body.extras['subtype'] != null => _chat.sendRich(
        room,
        body,
      ),
      MessageType.text => _chat.sendText(
        room,
        body.text,
        clientMessageId: body.id,
        replyTo: item.reply,
        replySenderName: item.replyName,
      ),
      MessageType.file => _chat.sendFile(
        room,
        url,
        body.extras['fileName'] as String,
        body.extras['fileSize'] as int,
        clientMessageId: body.id,
        replyTo: item.reply,
        replySenderName: item.replyName,
      ),
      _ => _chat.sendMedia(
        room,
        body.type,
        url,
        caption: body.text,
        sticker: body.extras,
        clientMessageId: body.id,
        replyTo: item.reply,
        replySenderName: item.replyName,
        durationMs: item.durationMs,
        waveform: (body.extras['waveform'] as List?)?.cast<int>() ?? const [],
        albumId: body.extras['albumId'] as String? ?? '',
      ),
    };
  }
}
