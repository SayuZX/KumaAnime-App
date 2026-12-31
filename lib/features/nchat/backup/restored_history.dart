import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

import '../settings/storage/downloads.dart' show storageOwner;
import 'drive.dart';

String _hash(String value) => sha256.convert(utf8.encode(value)).toString();

/// A lazy, indexed cache. Live chat owns the current window and never has to
/// load a room's entire backup to read the next page. Store only server-visible
/// rows, not account credentials, local paths or upload/outbox state.
class HistoryIndex {
  HistoryIndex(this.owner, this.box);
  final String owner;
  final LazyBox<String> box;

  String _prefix(String room) => '${_hash(jsonEncode([owner, room]))}:';
  String _timestamp(DateTime value) =>
      value.microsecondsSinceEpoch.toString().padLeft(19, '0');

  int _lowerBound(String key) {
    var start = 0, end = box.length;
    while (start < end) {
      final mid = (start + end) ~/ 2;
      if ((box.keyAt(mid) as String).compareTo(key) < 0) {
        start = mid + 1;
      } else {
        end = mid;
      }
    }
    return start;
  }

  Future<void> insert(String room, Iterable<ChatMessage> messages) async {
    final prefix = _prefix(room);
    final entries = <String, String>{};
    for (final message in messages) {
      final time = message.createdAt;
      final id = message.id;
      if (message.extras['viewOnce'] == true ||
          message.isHiddenFor(owner) ||
          message.deleted ||
          time == null ||
          id.isEmpty ||
          id.length > 160 ||
          id.codeUnits.any((unit) => unit > 127))
        continue;
      final key = '$prefix${_timestamp(time)}:$id';
      if (box.containsKey(key)) continue;
      entries[key] = jsonEncode({
        ...message.toMap(),
        'id': id,
        'createdAt': time.toUtc().toIso8601String(),
      });
    }
    if (entries.isNotEmpty) await box.putAll(entries);
  }

  Future<void> refresh(String room, Iterable<ChatMessage> messages) async {
    final prefix = _prefix(room);
    final deleted = <String>[];
    final updated = <String, String>{};
    for (final row in messages) {
      final time = row.createdAt;
      if (time == null) continue;
      final key = '$prefix${_timestamp(time)}:${row.id}';
      if (!box.containsKey(key)) continue;
      if (row.extras['viewOnce'] == true || row.isHiddenFor(owner) || row.deleted) {
        deleted.add(key);
      } else {
        updated[key] = jsonEncode({
          ...row.toMap(),
          'id': row.id,
          'createdAt': time.toUtc().toIso8601String(),
        });
      }
    }
    if (deleted.isNotEmpty) await box.deleteAll(deleted);
    if (updated.isNotEmpty) {
      updated.removeWhere((key, _) => !box.containsKey(key));
      await box.putAll(updated);
    }
  }

  Future<List<ChatMessage>> older(
    String room, {
    DateTime? before,
    String? beforeId,
    int limit = 30,
  }) async {
    final prefix = _prefix(room);
    final cursor = before == null
        ? '$prefix~'
        : '$prefix${_timestamp(before)}:${beforeId ?? ''}';
    final result = <ChatMessage>[];
    var i = _lowerBound(cursor);
    while (i > 0 && result.length < limit) {
      i--;
      if (i >= box.length) break;
      final key = box.keyAt(i) as String;
      if (!key.startsWith(prefix)) break;
      final raw = await box.get(key);
      if (raw == null) continue;
      final row = jsonDecode(raw) as Map<String, dynamic>;
      final message = ChatMessage.fromMap(row, row['id'] as String);
      if (message.extras['viewOnce'] != true &&
          !message.deleted &&
          !message.isHiddenFor(owner)) {
        result.add(message);
      }
    }
    return result;
  }

  Future<void> clear(String room) async {
    final prefix = _prefix(room);
    final keys = <String>[];
    for (var i = _lowerBound(prefix); i < box.length; i++) {
      final key = box.keyAt(i) as String;
      if (!key.startsWith(prefix)) break;
      keys.add(key);
    }
    if (keys.isNotEmpty) await box.deleteAll(keys);
  }
}

abstract final class RestoredHistory {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static final _opening = <String, Future<HistoryIndex>>{};
  static String _name(String owner) => 'nchat_restore_${_hash(owner)}';

  static Future<HistoryIndex> _open(String owner) {
    final name = _name(owner);
    if (Hive.isBoxOpen(name))
      return Future.value(HistoryIndex(owner, Hive.lazyBox<String>(name)));
    return _opening.putIfAbsent(name, () async {
      try {
        var key = await _storage.read(key: name);
        if (key == null) {
          key = base64Encode(Hive.generateSecureKey());
          await _storage.write(key: name, value: key);
        }
        return HistoryIndex(
          owner,
          await Hive.openLazyBox<String>(
            name,
            encryptionCipher: HiveAesCipher(base64Decode(key)),
          ),
        );
      } finally {
        _opening.remove(name);
      }
    });
  }

  static Future<void> insert(
    String owner,
    String room,
    List<ChatMessage> rows,
  ) async {
    if (owner != storageOwner) throw accountChanged;
    final cache = await _open(owner);
    if (owner != storageOwner) throw accountChanged;
    await cache.insert(room, rows);
  }

  static Future<List<ChatMessage>> older(
    String owner,
    String room, {
    DateTime? before,
    String? beforeId,
    int limit = 30,
  }) async {
    if (owner != storageOwner || !Hive.isBoxOpen(_name(owner)) && !await Hive.boxExists(_name(owner)))
      return const [];
    final index = await _open(owner);
    final rows = await index.older(
      room,
      before: before,
      beforeId: beforeId,
      limit: limit,
    );
    return owner == storageOwner ? rows : const [];
  }

  static Future<void> refresh(
    String owner,
    String room,
    List<ChatMessage> rows,
  ) async {
    if (rows.isEmpty ||
        owner != storageOwner ||
        !Hive.isBoxOpen(_name(owner)) && !await Hive.boxExists(_name(owner)))
      return;
    final index = await _open(owner);
    if (owner == storageOwner) await index.refresh(room, rows);
  }

  static Future<void> clear(String owner, String room) async {
    if (owner.isEmpty || !await Hive.boxExists(_name(owner))) return;
    await (await _open(owner)).clear(room);
  }

  static Future<void> clearOwner(String owner) async {
    if (owner.isEmpty || !await Hive.boxExists(_name(owner))) return;
    final cache = await _open(owner);
    await cache.box.clear();
  }
}
