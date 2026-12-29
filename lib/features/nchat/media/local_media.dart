import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:mime/mime.dart';
import 'package:path_provider/path_provider.dart';

import 'reference.dart';

part 'local_files.dart';
part 'local_index.dart';
part 'local_operations.dart';

const _intent = 'import';

/// Application support, never temporary storage, gallery or public downloads.
/// One serial writer per Hive box across all callers, including Drive restore.
final class LocalMedia {
  LocalMedia._(this.owner, this._root, this._box);

  final String owner;
  final Directory _root;
  final Box<String> _box;
  final _references = <(String, String), Set<String>>{};
  final _verified = <String, _Stamp>{};
  final _damaged = <String, _Stamp>{};
  final _readers = <String, int>{};
  final _active = <String>{};
  Future<void> _pending = Future.value();
  static final _instances = Expando<Future<LocalMedia>>();
  static final _changes = ValueNotifier(0);
  static Listenable get changes => _changes;
  static String? _changedId, _changedOwner;
  static String? get changedId => _changedId;
  static String? get changedOwner => _changedOwner;

  void _changed([String? id]) {
    _changedId = id;
    _changedOwner = owner;
    _changes.value++;
  }

  static Future<LocalMedia> open(String owner, {Directory? support}) async {
    if (owner.trim().isEmpty) throw const FormatException('media_account');
    final base = support ?? await getApplicationSupportDirectory();
    final account = _hash(owner);
    final root = Directory('${base.path}/nchat-media-v1/$account');
    final name = 'nchat_media_$account';
    if (!Hive.isBoxOpen(name)) {
      await _directory(root.parent, create: true);
      await _directory(root, create: true);
      for (final suffix in ['hive', 'hivec', 'lock']) {
        if (await FileSystemEntity.isLink('${root.path}/$name.$suffix')) {
          throw const FileSystemException('unsafe_media_index');
        }
      }
    }
    final box = await Hive.openBox<String>(name, path: root.path);
    if (box.path == null || File(box.path!).parent.path != root.path) {
      throw StateError('media_store_conflict');
    }
    final existing = _instances[box];
    if (existing != null) return existing;
    final vault = LocalMedia._(owner, root, box);
    final opening = vault._initialize();
    _instances[box] = opening;
    try {
      return await opening;
    } finally {
      if (!vault._initialized) _instances[box] = null;
    }
  }

  bool _initialized = false;
  Future<LocalMedia> _initialize() async {
    await _checkRoot();
    await _recover();
    for (final row in _rows) {
      _index(row);
    }
    _initialized = true;
    return this;
  }

  Future<T> _serial<T>(Future<T> Function() operation) {
    final previous = _pending;
    final done = Completer<void>();
    _pending = done.future;
    return previous.then((_) async {
      try {
        await _checkRoot();
        if (_box.containsKey(_intent)) await _recover();
        return await operation();
      } finally {
        done.complete();
      }
    });
  }

  /// Coordinator lookup, including unpublished transfers. Callers must bind
  /// it to the room before use. The inventory excludes hidden inbound offers.
  Future<MediaEntry?> entry(String id) => _serial(() async {
    final row = _read(id);
    if (row == null || row._removed) return null;
    return await _verify(row) ? row : null;
  });

  Future<File?> find(String room, String id) => _serial(() async {
    final row = _read(id);
    if (row == null ||
        row.room != room ||
        row._removed ||
        !await _verify(row)) {
      return null;
    }
    final now = DateTime.now();
    if (now.isAfter(row.lastAccessed)) {
      try {
        await _box.put(id, row._encode(accessed: now));
      } on FileSystemException {
        // A full volume must not prevent opening a verified offline original.
      }
    }
    return row.file;
  });

  /// Pin a verified original for a long-running consumer (e.g. Drive upload)
  /// without holding the writer queue during network I/O.
  Future<T> withEntry<T>(MediaEntry entry, Future<T> Function(File) use) async {
    final file = await _serial(() async {
      final row = _current(entry);
      if (row == null || !await _verify(row)) throw StateError('media_missing');
      _readers.update(row.file.path, (count) => count + 1, ifAbsent: () => 1);
      return row.file;
    });
    try {
      return await use(file);
    } finally {
      final remaining = _readers[file.path]! - 1;
      if (remaining == 0) {
        _readers.remove(file.path);
      } else {
        _readers[file.path] = remaining;
      }
    }
  }

  Future<({List<MediaEntry> present, List<MediaEntry> missing})> inventory({
    String? room,
  }) => _serial(() async {
    final present = <MediaEntry>[];
    final missing = <MediaEntry>[];
    final measured = <String, _Stamp?>{};
    for (final row in _rows) {
      if (room != null && row.room != room ||
          !row.sent && row.messageId.isEmpty) {
        continue;
      }
      final path = row.file.path;
      if (!row._removed && !measured.containsKey(path)) {
        measured[path] = await _measure(row.file);
      }
      final stamp = measured[path];
      if (row._removed ||
          stamp == null ||
          stamp.size != row.size ||
          _damaged[path] == stamp) {
        missing.add(row);
      } else {
        row._stamp = stamp;
        present.add(row);
      }
    }
    return (present: present, missing: missing);
  });

  Future<List<MediaEntry>> entries({String? room}) async =>
      (await inventory(room: room)).present;

  Future<List<MediaEntry>> missing({String? room}) async =>
      (await inventory(room: room)).missing;

  Future<MediaEntry> persist({
    required String room,
    required String id,
    required String messageId,
    required File source,
    required Map<String, dynamic> metadata,
    required String checksum,
    required bool sent,
    bool restored = false,
    DateTime? created,
  }) => _serial(() async {
    if (!_transferPattern.hasMatch(id) ||
        room.trim().isEmpty ||
        !_checksumPattern.hasMatch(checksum) ||
        created != null && created.microsecondsSinceEpoch <= 0) {
      throw const FormatException('media_identity');
    }
    final old = _read(id);
    if (old != null &&
        (old.room != room ||
            old.checksum != checksum ||
            old.sent != sent ||
            old.messageId.isNotEmpty &&
                messageId.isNotEmpty &&
                old.messageId != messageId)) {
      throw const FormatException('media_conflict');
    }
    final stamp = await _stat(source);
    if (stamp == null)
      throw const FileSystemException('media_input_unavailable');
    if (stamp.size == 0 ||
        metadata['fileSize'] != null && metadata['fileSize'] != stamp.size) {
      throw const FormatException('media_size');
    }
    final message = old != null && restored
        ? old.metadata
        : _message(id, metadata, stamp.size);
    final alias = _references[(room, checksum)]?.firstOrNull;
    final file = alias != null
        ? _read(alias)!.file
        : _blob(room, checksum, _extension(message));
    final now = DateTime.now();
    final row = MediaEntry._(
      id: id,
      owner: owner,
      room: room,
      messageId: old != null && old.messageId.isNotEmpty
          ? old.messageId
          : messageId,
      checksum: checksum,
      size: stamp.size,
      file: file,
      sent: sent,
      backedUp: restored || old?.backedUp == true,
      metadata: message,
      created: old?.created ?? created ?? now,
      lastAccessed: now,
      revision: (old?._revision ?? 0) + 1,
      removed: false,
    );
    await _import(row, source);
    _changed(id);
    return row;
  });
}
