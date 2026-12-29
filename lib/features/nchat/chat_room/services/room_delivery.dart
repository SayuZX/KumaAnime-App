import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/features/nchat/widgets/room_outbox.dart';
import 'package:path_provider/path_provider.dart';

typedef _Scope = ({String owner, String room});

/// One FIFO writer per room, independent of any route. The upload URL is
/// checkpointed before sending, so retrying a lost ACK reuses both IDs.
class RoomDelivery {
  RoomDelivery._();
  static final instance = RoomDelivery._();
  final _chat = ChatService.instance;
  final _boxes = <_Scope, RoomOutbox>{};
  final _busy = <_Scope>{};
  final _retry = <_Scope, Timer>{};
  final _attempt = <_Scope, int>{};
  String? _restored;

  Future<Box<dynamic>> _storage() => Hive.openBox<dynamic>('nchat_outbox_v1');

  RoomOutbox box(String owner, String room) =>
      _boxes.putIfAbsent((owner: owner, room: room), RoomOutbox.new);

  Future<void> resume() async {
    final owner = _chat.uid;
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
        if (owner != _chat.uid) return;
        if (_restored != owner) {
          for (final row in store.values.whereType<Map>()) {
            if ((row['body'] as Map)['senderId'] != owner) continue;
            final restored = PendingText.fromMap(row)..saving = false;
            box(owner, row['room'] as String).stage(restored);
          }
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
    if (owner != _chat.uid) return false;
    final scope = (owner: owner, room: room);
    final queue = box(owner, room);
    queue.stage(item);
    try {
      final store = await _storage();
      if (item.localPath.isNotEmpty) {
        final root = await getApplicationSupportDirectory();
        final dir = await Directory('${root.path}/nchat_outbox')
            .create(recursive: true);
        final suffix =
            RegExp(r'\.[a-zA-Z0-9]{1,10}$')
                .firstMatch(item.localPath)
                ?.group(0) ??
            '';
        final path = '${dir.path}/${item.message.id}$suffix';
        if (item.localPath != path) {
          await File(item.localPath).copy(path);
          item.localPath = path;
        }
      }
      await store.put(item.message.id, item.toMap(room));
      item.saving = false;
      if (!identical(queue, _boxes[scope])) {
        if (_chat.uid == owner) {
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

  Future<void> retry(String room, PendingText item) async {
    final scope = (owner: item.message.senderId, room: room);
    if (_chat.uid != scope.owner ||
        _boxes[scope]?.contains(item) != true ||
        item.submitting ||
        item.saving)
      return;
    final failedWrite = item.error == 'storage';
    final previousFailure = item.failed;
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
    queue.discard(item);
    await _forget(item);
    if (queue.length == 0) _retry.remove(scope)?.cancel();
    unawaited(_drain(scope));
  }

  void acknowledge(RoomOutbox queue, List<ChatMessage> rows) {
    for (final item in queue.acknowledge(rows)) {
      if (item.serverId == null) unawaited(_forget(item));
    }
  }

  Future<void> _forget(PendingText item) async {
    try {
      final store = await _storage();
      await store.delete(item.message.id);
      if (item.localPath.isNotEmpty) {
        final file = File(item.localPath);
        if (file.parent.path.endsWith('/nchat_outbox') &&
            file.uri.pathSegments.last.startsWith(item.message.id) &&
            await file.exists()) {
          await file.delete();
        }
      }
    } on HiveError catch (error) {
      Logs.messages.log('Outbox removal failed: ${error.runtimeType}');
    } on Exception catch (error) {
      Logs.messages.log('Outbox cleanup failed: ${error.runtimeType}');
    }
  }

  Future<void> _drain(_Scope scope) async {
    final queue = _boxes[scope];
    if (queue == null || _retry.containsKey(scope) || !_busy.add(scope)) return;
    bool active() =>
        _chat.uid == scope.owner && identical(queue, _boxes[scope]);
    try {
      while (active()) {
        final item = queue.snapshot.reversed
            .where((i) => !i.failed && i.serverId == null)
            .firstOrNull;
        if (item == null || item.saving) break;
        item.waiting = false;
        try {
          final store = await _storage();
          if (!active() || !queue.contains(item)) continue;
          if (item.reply?.isExpired == true)
            throw const NovaMemberException(
              'failed-precondition',
              'message_removed',
            );
          if (item.localPath.isNotEmpty && item.uploaded.isEmpty) {
            final cancel = item.cancellation = Completer<void>();
            item.progress.value = null;
            queue.changed(item);
            final result = await MediaUploadService.upload(
              scope.room,
              item.localPath,
              kind: switch (item.message.type) {
                MessageType.image => ChatMediaKind.image,
                MessageType.audio => ChatMediaKind.audio,
                MessageType.video => ChatMediaKind.video,
                _ => ChatMediaKind.document,
              },
              original: item.original,
              cancel: cancel.future,
              onProgress: (value) {
                if (!cancel.isCompleted)
                  item.progress.value = value.clamp(0.0, 1.0);
              },
            );
            item.cancellation = null;
            if (!active() || !queue.contains(item)) continue;
            if (!result.ok)
              throw NovaMemberException(
                result.code == 'media-upload-failed'
                    ? 'unavailable'
                    : 'invalid-argument',
                result.code ?? 'upload_failed',
              );
            item.uploaded = result.url!;
          }
          item.submitting = true;
          if (item.uploaded.isNotEmpty)
            await store.put(item.message.id, item.toMap(scope.room));
          if (!active() || !queue.contains(item)) continue;
          queue.changed(item);
          final id = await _submit(scope.room, item);
          if (id == null || id.isEmpty)
            throw const NovaMemberException('invalid-argument', 'empty');
          item.serverId = id;
          _attempt.remove(scope);
          if (queue.contains(item)) {
            await _forget(item);
            if (!queue.observed) queue.discard(item);
          }
          if (item.bot && active()) {
            unawaited(_botCommand(scope.room, id));
          }
        } on HiveError catch (error) {
          item.error = 'storage';
          item.failed = true;
          Logs.messages.log('Outbox write failed: ${error.runtimeType}');
        } on Exception catch (error) {
          if (!active() || !queue.contains(item)) continue;
          item.error = error is NovaMemberException ? error.message : null;
          item.waiting = transient(error);
          item.failed = !item.waiting;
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
        if (scope.owner == _chat.uid) unawaited(_drain(scope));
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
      error is NovaMemberException &&
          const {
            'unavailable',
            'deadline-exceeded',
            'aborted',
            'internal',
            'unauthenticated',
          }.contains(error.code);

  Future<void> _botCommand(String room, String id) async {
    try {
      await VerifiedClaimService.instance.botCommand(room, id);
    } on Exception catch (error) {
      Logs.messages.log('Bot command failed: ${error.runtimeType}');
    }
  }

  Future<String?> _submit(String room, PendingText item) {
    final body = item.message;
    final url = item.uploaded.isEmpty ? body.mediaUrl : item.uploaded;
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
