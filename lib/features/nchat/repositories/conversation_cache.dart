import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

class ConversationCache {
  Future<void> _pending = Future.value();
  String _prefix(String uid) => 'chat_index:$uid:';
  String _entry(String uid, String id) =>
      '${_prefix(uid)}${sha256.convert(utf8.encode(id))}';

  Iterable<Conversation> read(Box box, String uid) sync* {
    final prefix = _prefix(uid);
    final keys = box.keys.whereType<String>().where(
      (key) => key.startsWith(prefix),
    );
    final records = keys.isEmpty
        ? (box.get('chat_conversations:$uid') as List? ?? const [])
        : keys.map((key) => box.get(key));
    for (final entry in records.whereType<Map>()) {
      if (entry['id'] is String)
        yield Conversation.fromMap(
          Map<String, dynamic>.from(entry),
          entry['id'],
        );
    }
  }

  /// Persist changed rows only. A complete authorized snapshot supersedes the
  /// legacy 50-row view; a partial page must never evict unmentioned rooms.
  Future<void> write(
    String uid,
    List<Conversation> changes, {
    bool full = false,
    List<String> removed = const [],
  }) {
    return _pending = _pending.then((_) async {
      try {
        final box = await appBox();
        final updates = {
          for (final row in changes)
            _entry(uid, row.id): row.toMap()..['id'] = row.id,
        };
        final prefix = _prefix(uid);
        final stale = <String>{
          for (final id in removed) _entry(uid, id),
          if (full) ...[
            'chat_conversations:$uid',
            ...box.keys.whereType<String>().where(
              (key) => key.startsWith(prefix) && !updates.containsKey(key),
            ),
          ],
        };
        if (updates.isNotEmpty) await box.putAll(updates);
        if (stale.isNotEmpty) await box.deleteAll(stale);
      } on HiveError catch (e) {
        Logs.messages.log('Inbox cache: ${e.runtimeType}');
      } on IOException catch (e) {
        Logs.messages.log('Inbox storage: ${e.runtimeType}');
      }
    });
  }
}
