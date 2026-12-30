import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'codec.dart';
import 'drive.dart';

typedef Data = Map<String, dynamic>;

final _hash = RegExp(r'^[0-9a-f]{64}$');
String _text(Data data, String key) {
  final value = data[key];
  if (value is! String || value.isEmpty) throw invalidBackup;
  return value;
}

int _count(Data data, String key) {
  final value = data[key];
  if (value is! int || value < 0) throw invalidBackup;
  return value;
}

class BackupBlock {
  const BackupBlock(this.id, this.size, this.digest, this.wire);
  final String id, digest, wire;
  final int size;

  factory BackupBlock.parse(Object? value) {
    if (value case [String id, int size, String digest, String wire]) {
      if (id.isNotEmpty &&
          size > 0 &&
          size <= BackupKey.blockSize &&
          _hash.hasMatch(digest) &&
          _hash.hasMatch(wire)) {
        return BackupBlock(id, size, digest, wire);
      }
    }
    throw invalidBackup;
  }

  List<Object> encode() => [id, size, digest, wire];
}

class BackupFile {
  BackupFile(this.digest, this.blocks);
  final String digest;
  final List<BackupBlock> blocks;
  late final int size = blocks.fold(0, (sum, block) => sum + block.size);

  factory BackupFile.parse(Object? value) {
    if (value case [String digest, List parts]) {
      if (_hash.hasMatch(digest) && parts.isNotEmpty) {
        return BackupFile(digest, parts.map(BackupBlock.parse).toList());
      }
    }
    throw invalidBackup;
  }

  List<Object> encode() => [digest, blocks.map((b) => b.encode()).toList()];
}

enum BackupKind { chat, preferences, attachment, cached, wallpaper }

class BackupItem {
  const BackupItem(
    this.kind,
    this.room,
    this.id,
    this.file, {
    this.message = '',
    this.created = 0,
    this.sent = false,
  });
  final BackupKind kind;
  final String room, id, message;
  final int created;
  final bool sent;
  final BackupFile file;
  bool get media => kind == BackupKind.attachment || kind == BackupKind.cached;

  factory BackupItem.parse(Object? data) {
    if (data is! Data) throw invalidBackup;
    final kind = BackupKind.values
        .where((kind) => kind.name == data['kind'])
        .firstOrNull;
    if (kind == null || data['room'] is! String) throw invalidBackup;
    final room = data['room'] as String;
    final id = _text(data, 'id');
    final file = BackupFile.parse(data['file']);
    final media = kind == BackupKind.attachment || kind == BackupKind.cached;
    if (room.contains('/') ||
        ((media || kind == BackupKind.chat) && room.isEmpty) ||
        (kind == BackupKind.attachment &&
            !RegExp(r'^[a-f0-9]{32}$').hasMatch(id)) ||
        (kind == BackupKind.cached && !_hash.hasMatch(id)) ||
        (kind == BackupKind.wallpaper && id != '${file.digest}.jpg'))
      throw invalidBackup;
    return BackupItem(
      kind,
      room,
      id,
      file,
      message: media ? _text(data, 'message') : '',
      created: media ? _count(data, 'created') : 0,
      sent: data['sent'] == true,
    );
  }

  Data encode() => {
    'kind': kind.name,
    'room': room,
    'id': id,
    'file': file.encode(),
    if (media) ...{'message': message, 'created': created, 'sent': sent},
  };
}

class BackupVersion {
  BackupVersion(this.head, this.date, this.rooms, this.items, this.index);
  final DriveFile head;
  final DateTime date;
  final int rooms;
  final List<BackupItem> items;
  final List<BackupBlock> index;
  late final int media = items.where((item) => item.media).length;
  late final int size = items.fold(0, (total, item) => total + item.file.size);
  Iterable<BackupBlock> get blocks sync* {
    yield* index;
    for (final item in items) {
      yield* item.file.blocks;
    }
  }
}

/// Drive objects are immutable encrypted blocks. Only a fully checked, renamed
/// snapshot is a commit. Document, attachment and checksum data stay encrypted.
class BackupArchive {
  BackupArchive._(this.drive, this.key, this._files, this.available) {
    for (final file in _files.values) {
      _byName[file.name] = file;
    }
  }
  final BackupDrive drive;
  final BackupKey key;
  final Map<String, DriveFile> _files;
  final _byName = <String, DriveFile>{};
  final _known = <String, BackupBlock>{};
  final _contents = <String, BackupFile>{};
  final versions = <BackupVersion>[];
  int? available;
  int damaged = 0;
  bool get hasData => _files.isNotEmpty;

  static Future<BackupArchive> open(
    BackupDrive drive,
    BackupKey key, {
    List<DriveFile>? files,
    int? quota,
  }) async {
    if (drive.scope != key.scope) throw accountChanged;
    final remote = files ?? await drive.list();
    final archive = BackupArchive._(drive, key, {
      for (final f in remote) f.id: f,
    }, files != null ? quota : await drive.available());
    for (final head in remote.where((f) => f.name == '${drive.scope}.v')) {
      try {
        final version = await archive._read(head);
        archive._remember(version);
      } on BackupFailure catch (error) {
        if (error.issue != BackupIssue.corrupt) rethrow;
        archive.damaged++;
      } on FormatException {
        archive.damaged++;
      }
    }
    if (archive.damaged > 0 && archive.versions.isEmpty)
      throw const BackupFailure(BackupIssue.locked);
    archive.versions.sort((a, b) => b.date.compareTo(a.date));
    return archive;
  }

  void _remember(BackupVersion version) {
    versions.insert(0, version);
    for (final block in version.blocks) {
      _known[block.digest] = block;
    }
    for (final item in version.items) {
      _contents[item.file.digest] = item.file;
    }
  }

  Map<String, String> get backedUp => {
    for (final version in versions.reversed)
      for (final item in version.items)
        if (item.kind == BackupKind.attachment) item.id: item.file.digest,
  };

  Future<BackupVersion> _read(DriveFile head) async {
    final clear = await key.decryptBlock(
      await drive.download(head),
      'manifest',
    );
    final root = jsonDecode(utf8.decode(clear));
    if (root is! Data || root['v'] != 1 || root['scope'] != key.scope)
      throw invalidBackup;
    final date = DateTime.fromMillisecondsSinceEpoch(
      _count(root, 'at'),
      isUtc: true,
    );
    final file = BackupFile.parse(root['index']);
    final manifest = await decodePage(await bytes(file));
    if (manifest is! List || manifest.length != _count(root, 'count'))
      throw invalidBackup;
    final items = manifest.map(BackupItem.parse).toList();
    final rooms = _count(root, 'rooms');
    if (rooms !=
        items
            .where((i) => i.kind == BackupKind.chat)
            .map((i) => i.room)
            .toSet()
            .length) {
      throw invalidBackup;
    }
    final version = BackupVersion(head, date, rooms, items, file.blocks);
    for (final block in version.blocks) {
      _match(block);
    }
    return version;
  }

  DriveFile _match(BackupBlock block) {
    final file = _files[block.id];
    if (file == null ||
        file.size != block.size + BackupKey.overhead ||
        file.checksum != block.wire ||
        !file.name.startsWith('${key.scope}.b.'))
      throw invalidBackup;
    return file;
  }

  Future<Uint8List> _readBlock(BackupBlock block) async {
    final file = _match(block);
    final suffix = 'b.${await key.address(block.digest)}';
    if (file.name != '${key.scope}.$suffix') throw invalidBackup;
    final bytes = await key.decryptBlock(await drive.download(file), suffix);
    if (bytes.length != block.size || checksum(bytes) != block.digest)
      throw invalidBackup;
    return bytes;
  }

  Future<Uint8List> bytes(BackupFile file) async {
    final result = BytesBuilder(copy: false);
    for (final block in file.blocks) {
      result.add(await _readBlock(block));
    }
    final data = result.takeBytes();
    if (checksum(data) != file.digest) throw invalidBackup;
    return data;
  }

  /// Restore into a caller-owned private staging directory, never in place.
  Future<void> download(
    BackupFile file,
    File stage, {
    void Function(int)? progress,
  }) async {
    await stage.create(exclusive: true);
    var valid = false;
    try {
      final out = await stage.open(mode: FileMode.write);
      try {
        for (final block in file.blocks) {
          final bytes = await _readBlock(block);
          await out.writeFrom(bytes);
          progress?.call(bytes.length);
        }
        await out.flush();
      } finally {
        await out.close();
      }
      if (await fileChecksum(stage) != file.digest) throw invalidBackup;
      valid = true;
    } finally {
      if (!valid && await stage.exists()) await stage.delete();
    }
  }

  Future<DriveFile> _upload(String suffix, Uint8List wire) async {
    if (available != null && wire.length > available!)
      throw const BackupFailure(BackupIssue.quota);
    final file = await drive.create(suffix, wire);
    _files[file.id] = file;
    _byName[file.name] = file;
    if (available != null) available = available! - wire.length;
    return file;
  }

  Future<BackupBlock> _writeBlock(Uint8List bytes) async {
    final digest = checksum(bytes);
    final found = _known[digest];
    if (found != null) return found;
    final name = 'b.${await key.address(digest)}';
    var file = _byName['${key.scope}.$name'];
    if (file != null) {
      // Resume an interrupted snapshot only after authenticating the orphan.
      try {
        await _readBlock(
          BackupBlock(file.id, bytes.length, digest, file.checksum),
        );
      } on BackupFailure catch (error) {
        if (error.issue != BackupIssue.corrupt) rethrow;
        file = null;
      }
    }
    file ??= await _upload(name, await key.encryptBlock(bytes, name));
    return _known[digest] = BackupBlock(
      file.id,
      bytes.length,
      digest,
      file.checksum,
    );
  }

  Future<BackupFile> storePage(Object data) async {
    final encoded = await encodePage(data);
    final digest = checksum(encoded);
    final existing = _contents[digest];
    if (existing != null) return existing;
    final blocks = <BackupBlock>[];
    for (
      var offset = 0;
      offset < encoded.length;
      offset += BackupKey.blockSize
    ) {
      final end = math.min(offset + BackupKey.blockSize, encoded.length);
      blocks.add(
        await _writeBlock(Uint8List.sublistView(encoded, offset, end)),
      );
    }
    return _contents[digest] = BackupFile(digest, blocks);
  }

  Future<BackupFile> storeFile(
    File file, {
    String? expected,
    void Function(int)? progress,
  }) async {
    final size = await file.length();
    final digest = expected ?? await fileChecksum(file);
    if (size == 0 || !_hash.hasMatch(digest)) throw invalidBackup;
    final existing = _contents[digest];
    if (existing != null && existing.size == size) {
      progress?.call(size);
      return existing;
    }
    final input = await file.open();
    final blocks = <BackupBlock>[];
    try {
      for (var position = 0; position < size;) {
        await drive.check();
        final bytes = await input.read(
          math.min(BackupKey.blockSize, size - position),
        );
        if (bytes.isEmpty) throw invalidBackup;
        blocks.add(await _writeBlock(bytes));
        position += bytes.length;
        progress?.call(bytes.length);
      }
    } finally {
      await input.close();
    }
    if (await fileChecksum(file) != digest) throw invalidBackup;
    return _contents[digest] = BackupFile(digest, blocks);
  }

  Future<BackupVersion> commit(List<BackupItem> items) async {
    final index = await storePage(items.map((item) => item.encode()).toList());
    final root = utf8.encode(
      jsonEncode({
        'v': 1,
        'scope': key.scope,
        'at': DateTime.now().millisecondsSinceEpoch,
        'rooms': items
            .where((item) => item.kind == BackupKind.chat)
            .map((item) => item.room)
            .toSet()
            .length,
        'count': items.length,
        'index': index.encode(),
      }),
    );
    final stage = await _upload('s', await key.encryptBlock(root, 'manifest'));
    final current = await drive.list();
    _files
      ..clear()
      ..addEntries(current.map((file) => MapEntry(file.id, file)));
    final BackupVersion verified;
    try {
      verified = await _read(stage);
    } on BackupFailure catch (error) {
      // A corrupt stage can never commit, and would block reclamation
      // on every later removal. Never delete after a possibly successful PATCH.
      if (error.issue == BackupIssue.corrupt) await _delete(stage);
      rethrow;
    }
    final head = await drive.publish(stage);
    final version = BackupVersion(
      head,
      verified.date,
      verified.rooms,
      verified.items,
      verified.index,
    );
    _files[head.id] = head;
    _remember(version);
    return version;
  }

  Future<void> _delete(DriveFile file) async {
    await drive.delete(file);
    _files.remove(file.id);
    if (_byName[file.name]?.id == file.id) _byName.remove(file.name);
    if (available != null) available = available! + file.size;
  }

  Future<void> remove(BackupVersion version) async {
    if (!versions.contains(version)) throw invalidBackup;
    await _delete(version.head);
    versions.remove(version);
    if (damaged != 0) return;
    final current = await drive.list();
    final remaining = versions.map((v) => v.head.id).toSet();
    if (current.any(
      (f) =>
          f.name == '${key.scope}.s' ||
          (f.name == '${key.scope}.v' && !remaining.contains(f.id)),
    ))
      return;
    final retained = versions.expand((v) => v.blocks).map((b) => b.id).toSet();
    final obsolete = version.blocks.map((b) => b.id).toSet().difference(retained);
    // A failed DELETE may already have reached Drive. Revalidate any orphan
    // before reusing it, even if cleanup stops halfway through.
    _known.removeWhere((_, block) => obsolete.contains(block.id));
    _contents.removeWhere(
      (_, file) => file.blocks.any((block) => obsolete.contains(block.id)),
    );
    for (final id in obsolete) {
      final file = _files[id];
      if (file != null) await _delete(file);
    }
  }

  static Future<void> deleteAll(BackupDrive drive) async {
    final files = await drive.list();
    for (final file in files.where((file) => file.name == '${drive.scope}.v')) {
      await drive.delete(file);
    }
    for (final file in files.where((file) => file.name != '${drive.scope}.v')) {
      await drive.delete(file);
    }
  }
}
