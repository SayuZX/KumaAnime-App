import 'dart:convert';

import 'package:sqflite/sqflite.dart';

const worldSaveBytes = 256 * 1024;

String worldOwner(String? uid, {required bool guest}) {
  if (guest) return uid == null ? 'guest' : 'guest:$uid';
  if (uid == null || uid.isEmpty) throw ArgumentError.notNull('uid');
  return 'account:$uid';
}

void _checkSize(String payload) {
  // A UTF-16 code unit encodes to at most three UTF-8 bytes.
  if (payload.length > worldSaveBytes ||
      (payload.length > worldSaveBytes ~/ 3 &&
          utf8.encode(payload).length > worldSaveBytes)) {
    throw const FormatException('world_save_too_large');
  }
}

Map<String, dynamic> _saveObject(Object? value) {
  if (value is! Map<String, dynamic> ||
      value['version'] != 1 ||
      value['progress'] is! Map ||
      value['progress']['player'] is! Map) {
    throw const FormatException('invalid_world_save');
  }
  return value;
}

Map<String, dynamic> decodeWorldSave(String payload) {
  _checkSize(payload);
  return _saveObject(jsonDecode(payload));
}

String encodeWorldSave(Map<String, dynamic> data) {
  final payload = jsonEncode(_saveObject(data));
  _checkSize(payload);
  return payload;
}

/// Revision identifies the cloud snapshot this local branch descends from.
/// The device timestamp is for display only; it never determines the winner.
class WorldSave {
  const WorldSave({
    this.payload,
    this.revision = 0,
    this.dirty = false,
    this.savedAt = 0,
  });

  final String? payload;
  final int revision;
  final bool dirty;
  final int savedAt;

  Map<String, dynamic>? decode() =>
      payload == null ? null : decodeWorldSave(payload!);

  WorldSave checkpoint(String text, int now) => text == payload
      ? this
      : WorldSave(payload: text, revision: revision, dirty: true, savedAt: now);

  WorldSave rebase(int base, {required bool pending}) => WorldSave(
    payload: payload,
    revision: base,
    dirty: pending,
    savedAt: savedAt,
  );

  /// Null means two different branches require an explicit player decision.
  WorldSave? reconcile({
    required WorldSave sent,
    required WorldSave remote,
    required bool playing,
  }) {
    if (revision != sent.revision || remote.revision < revision) {
      throw const FormatException('stale_world_revision');
    }
    if (remote.payload != null) {
      if (remote.payload == payload || (!playing && !dirty)) return remote;
      if (remote.payload != sent.payload) return null;
    } else if (remote.revision > revision &&
        (!sent.dirty || remote.revision != revision + 1)) {
      throw const FormatException('missing_world_snapshot');
    }
    // A checkpoint may have committed while the upload was in flight.
    if (remote.revision == revision) return this;
    return rebase(remote.revision, pending: payload != sent.payload);
  }
}

class NovaWorldStore {
  NovaWorldStore._(this._db, this._owner);

  final Database _db;
  final String _owner;

  static Future<NovaWorldStore> open(String owner) async {
    final path = '${await getDatabasesPath()}/nova_world.db';
    final db = await openDatabase(
      path,
      version: 1,
      singleInstance: false,
      onCreate: (db, _) => db.execute('''
        CREATE TABLE saves (
          owner TEXT PRIMARY KEY NOT NULL,
          payload TEXT NOT NULL,
          revision INTEGER NOT NULL,
          dirty INTEGER NOT NULL,
          savedAt INTEGER NOT NULL
        )
      '''),
    );
    return NovaWorldStore._(db, owner);
  }

  Future<WorldSave> _read(DatabaseExecutor executor) async {
    final rows = await executor.query(
      'saves',
      where: 'owner = ?',
      whereArgs: [_owner],
    );
    if (rows.isEmpty) return const WorldSave();
    final row = rows.single;
    return WorldSave(
      payload: row['payload'] as String,
      revision: row['revision'] as int,
      dirty: row['dirty'] == 1,
      savedAt: row['savedAt'] as int,
    );
  }

  Future<WorldSave> read() => _read(_db);

  Future<WorldSave?> _change(WorldSave? Function(WorldSave) update) =>
      _db.transaction((txn) async {
        final previous = await _read(txn);
        final next = update(previous);
        if (next == null || next.payload == null || identical(next, previous))
          return next;
        await txn.insert('saves', {
          'owner': _owner,
          'payload': next.payload,
          'revision': next.revision,
          'dirty': next.dirty ? 1 : 0,
          'savedAt': next.savedAt,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        return next;
      });

  Future<void> checkpoint(String text) async {
    await _change(
      (current) =>
          current.checkpoint(text, DateTime.now().millisecondsSinceEpoch),
    );
  }

  Future<WorldSave?> reconcile(
    WorldSave sent,
    WorldSave remote, {
    required bool playing,
  }) => _change(
    (current) =>
        current.reconcile(sent: sent, remote: remote, playing: playing),
  );

  Future<void> choose(WorldSave remote, {required bool useCloud}) async {
    await _change((current) {
      if (current.revision >= remote.revision) {
        throw const FormatException('stale_world_choice');
      }
      return useCloud ? remote : current.rebase(remote.revision, pending: true);
    });
  }

  Future<void> close() => _db.close();
}
