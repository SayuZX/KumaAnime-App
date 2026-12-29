part of 'local_media.dart';

Future<FileSystemEntityType> _type(String path) =>
    FileSystemEntity.type(path, followLinks: false);

Future<bool> _directory(Directory dir, {bool create = false}) async {
  var type = await _type(dir.path);
  if (type == FileSystemEntityType.notFound) {
    if (!create) return false;
    await dir.create();
    type = await _type(dir.path);
  }
  if (type != FileSystemEntityType.directory) {
    throw const FileSystemException('unsafe_media_directory');
  }
  return true;
}

Future<_Stamp?> _stat(File file) async {
  if (await _type(file.path) != FileSystemEntityType.file) return null;
  final stat = await file.stat();
  if (stat.type != FileSystemEntityType.file) return null;
  return (size: stat.size, modified: stat.modified, changed: stat.changed);
}

// Hash the exact byte stream written, with at most one file chunk outstanding.
// Never capture the Hive box, caller's file handles or plugin objects in the
// worker isolate. The caller serializes imports and verification per account.
Future<String> _digest(String path, [String? output]) => Isolate.run(() async {
  final input = File(path).openRead();
  if (output == null) return (await sha256.bind(input).single).toString();
  final file = File(output);
  await file.create(exclusive: true);
  final sink = await file.open(mode: FileMode.writeOnly);
  try {
    final digest = await sha256
        .bind(
          input.asyncMap((bytes) async {
            await sink.writeFrom(bytes);
            return bytes;
          }),
        )
        .single;
    await sink.flush();
    return digest.toString();
  } finally {
    await sink.close();
  }
});

extension _Files on LocalMedia {
  Directory get _temporary => Directory('${_root.path}/staging');
  File get _partial => File('${_root.path}/import.part');

  Future<void> _checkRoot() async {
    if (!await _directory(_root.parent) || !await _directory(_root)) {
      throw const FileSystemException('media_store_missing');
    }
  }

  Future<_Stamp?> _measure(File file) async {
    if (!await _directory(file.parent)) return null;
    return _stat(file);
  }

  Future<bool> _verify(MediaEntry entry) async {
    final file = entry.file;
    final stamp = await _measure(file);
    if (stamp == null || stamp.size != entry.size) return false;
    if (_verified[file.path] != stamp) {
      final digest = await _digest(file.path);
      if (digest != entry.checksum || await _measure(file) != stamp) {
        _damaged[file.path] = stamp;
        return false;
      }
      _remember(file, stamp);
    }
    entry._stamp = stamp;
    return true;
  }

  void _remember(File file, _Stamp stamp) {
    _damaged.remove(file.path);
    _verified[file.path] = stamp;
  }

  // A durable intent bridges the only non-transactional boundary, between
  // same-volume atomic rename and the Hive commit. Never publish a partial.
  Future<void> _recover() async {
    final raw = _box.get(_intent);
    if (raw != null) {
      final data = jsonDecode(raw);
      final entry = data is _Data && data['id'] is String
          ? _read(data['id'], intent: raw)
          : null;
      if (entry == null) throw const FormatException('invalid_media_intent');
      if (await _verify(entry)) await _store(entry);
      await _box.delete(_intent);
    }
    await _dropPartial();
  }

  Future<void> _dropPartial() async {
    final partial = _partial;
    final type = await _type(partial.path);
    if (type == FileSystemEntityType.file) {
      await partial.delete();
    } else if (type != FileSystemEntityType.notFound) {
      throw const FileSystemException('unsafe_media_partial');
    }
  }

  Future<void> _import(MediaEntry entry, File source) async {
    final target = entry.file;
    await _directory(target.parent, create: true);
    final type = await _type(target.path);
    if (type != FileSystemEntityType.file &&
        type != FileSystemEntityType.notFound) {
      throw const FileSystemException('unsafe_media_file');
    }
    final reuse = type == FileSystemEntityType.file && await _verify(entry);
    if (reuse) {
      if (source.path != target.path &&
          await _digest(source.path) != entry.checksum) {
        throw const FormatException('media_checksum');
      }
      await _store(entry);
      return;
    }
    if (_readers.containsKey(target.path)) throw StateError('media_in_use');
    final partial = _partial;
    try {
      if (await _digest(source.path, partial.path) != entry.checksum ||
          await partial.length() != entry.size) {
        throw const FormatException('media_checksum');
      }
      await _box.put(_intent, entry._encode());
      await _box.flush();
      await _directory(target.parent, create: true);
      await partial.rename(target.path);
      final stamp = await _stat(target);
      if (stamp == null || stamp.size != entry.size) {
        throw const FileSystemException('media_write_failed');
      }
      _remember(target, stamp);
      entry._stamp = stamp;
      await _store(entry);
      await _box.delete(_intent);
    } finally {
      await _dropPartial();
    }
  }

  Directory _stage(String id) => Directory('${_temporary.path}/$id');

  Future<bool> _safeContents(Directory directory, {DateTime? before}) async {
    if (before != null && !(await directory.stat()).modified.isBefore(before)) {
      return false;
    }
    await for (final child in directory.list(
      followLinks: false,
      recursive: true,
    )) {
      if (child is! File && child is! Directory) return false;
      if (before != null && !(await child.stat()).modified.isBefore(before)) {
        return false;
      }
    }
    return true;
  }
}
