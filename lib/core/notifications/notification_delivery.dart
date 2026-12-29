import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';

/// Tracks only opaque event IDs, never message text. Android can deliver the
/// same event to two different Flutter engines across a lifecycle transition.
final class NotificationDelivery {
  NotificationDelivery(this.directory);

  final Directory directory;
  static final _inFlight = <String, Future<void>>{};
  static Future<NotificationDelivery> open() async {
    final cache = await getTemporaryDirectory();
    final dir = await Directory('${cache.path}/nchat_push')
        .create(recursive: true);
    return NotificationDelivery(dir);
  }

  File _file(String uid, String room) => File(
    '${directory.path}/${sha256.convert(utf8.encode(jsonEncode([uid, room])))}',
  );

  Future<bool> activity(
    String uid,
    Map<String, String> data,
    Future<void> Function() present,
  ) async {
    final event = data['updateId'];
    if (event == null || event.isEmpty) {
      await present();
      return true;
    }
    // Non-chat events may arrive out of order and lack a timestamp.
    return receive(uid, 'activity/${data['kind']}', event, 0, present);
  }

  Future<bool> receive(
    String uid,
    String room,
    String event,
    int sentAt,
    Future<void> Function() present, {
    bool clear = false,
  }) async {
    final file = _file(uid, room);
    final key = file.path;
    // POSIX locks don't exclude another async callback in this isolate.
    final previous = _inFlight[key];
    final completed = Completer<void>();
    _inFlight[key] = completed.future;
    try {
      if (previous != null) await previous;
      return await _record(file, event, sentAt, present, clear);
    } finally {
      if (_inFlight[key] == completed.future) _inFlight.remove(key);
      completed.complete();
    }
  }

  Future<bool> _record(
    File file,
    String event,
    int sentAt,
    Future<void> Function() present,
    bool clear,
  ) async {
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.lock(FileLock.blockingExclusive);
      final length = await handle.length();
      await handle.setPosition(0);
      final lines = length == 0 || length > 4096
          ? <String>[]
          : utf8
                .decode(await handle.read(length), allowMalformed: true)
                .split('\n');
      final newest = int.tryParse(lines.firstOrNull ?? '') ?? 0;
      // A read includes the message at its exact timestamp, even when the
      // clear arrived first. Keep the first line compatible with older logs.
      if (sentAt < newest ||
          sentAt == newest && lines.elementAtOrNull(1) == 'read')
        return false;
      final digest = sha256.convert(utf8.encode(event)).toString();
      if (!clear && lines.contains(digest)) return false;
      await present();
      final recent = [
        clear ? 'read' : digest,
        ...lines.skip(1).where((line) => line != 'read').take(15),
      ];
      await handle.truncate(0);
      await handle.setPosition(0);
      await handle.writeString([sentAt, ...recent].join('\n'));
      return true;
    } finally {
      await handle.close();
    }
  }
}
