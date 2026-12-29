part of 'local_media.dart';

extension LocalMediaOperations on LocalMedia {
  Future<void> published(
    String id,
    String messageId, {
    Map<String, dynamic>? metadata,
  }) => _serial(() async {
    if (messageId.isEmpty) throw const FormatException('media_message');
    final row = _read(id);
    if (row == null || row._removed || row.messageId == messageId) return;
    if (row.messageId.isNotEmpty) throw const FormatException('media_conflict');
    await _box.put(
      id,
      row._encode(
        publishedId: messageId,
        revision: row._revision + 1,
        updated: metadata == null
            ? null
            : _message(id, {...row.metadata, ...metadata}, row.size),
      ),
    );
    await _box.flush();
    _changed(id);
  });

  Future<void> markBackedUp(String id, String checksum) => _serial(() async {
    final row = _read(id);
    if (row == null || row.checksum != checksum || row.backedUp) return;
    await _box.put(id, row._encode(backup: true));
    await _box.flush();
    _changed(id);
  });

  /// Replace the backup flags only after Drive has validated its manifest.
  Future<void> syncBackups(Map<String, String> checksumsById) =>
      _serial(() async {
        final changes = <String, String>{};
        for (final row in _rows) {
          final included = checksumsById[row.id] == row.checksum;
          if (included != row.backedUp) {
            changes[row.id] = row._encode(backup: included);
          }
        }
        if (changes.isEmpty) return;
        await _box.putAll(changes);
        await _box.flush();
        _changed();
      });

  MediaEntry? _current(MediaEntry snapshot) {
    final row = _read(snapshot.id);
    if (row == null ||
        row._removed ||
        row.owner != snapshot.owner ||
        row.room != snapshot.room ||
        row.checksum != snapshot.checksum ||
        row.file.path != snapshot.file.path ||
        row._revision != snapshot._revision) {
      return null;
    }
    return row;
  }

  /// Unlink just this reference. Physical space is reclaimed only when the
  /// final reference is removed. Retain message identity for restore/resend.
  Future<bool> remove(MediaEntry entry) => _serial(() async {
    final row = _current(entry);
    if (row == null ||
        row.messageId.isEmpty ||
        entry._stamp == null ||
        entry.backedUp && !row.backedUp)
      return false;
    return _remove(row, entry._stamp);
  });

  Future<void> discardPending(String id) => _serial(() async {
    final row = _read(id);
    if (row == null || row.messageId.isNotEmpty) return;
    if (!await _remove(row, null)) throw StateError('media_in_use');
  });

  Future<bool> _remove(MediaEntry row, _Stamp? expected) async {
    final path = row.file.path;
    if (_readers.containsKey(path) || _active.contains(row.id)) return false;
    final key = (row.room, row.checksum);
    final aliases = _references[key];
    if (aliases == null || !aliases.contains(row.id)) return false;
    final stamp = await _measure(row.file);
    if (expected != null && stamp != expected) return false;
    if (aliases.length == 1 && stamp != null) {
      await row.file.delete();
      _verified.remove(path);
      _damaged.remove(path);
    }
    if (row.messageId.isEmpty) {
      await _box.delete(row.id);
    } else {
      await _box.put(
        row.id,
        row._encode(removed: true, revision: row._revision + 1),
      );
    }
    aliases.remove(row.id);
    if (aliases.isEmpty) _references.remove(key);
    await _box.flush();
    _changed(row.id);
    return true;
  }

  Future<Directory> staging(String id) => _serial(() async {
    if (!_transferPattern.hasMatch(id)) throw const FormatException('media_id');
    if (_active.contains(id)) throw StateError('transfer_in_use');
    final dir = _stage(id);
    await _directory(_temporary, create: true);
    await _directory(dir, create: true);
    if (!await _safeContents(dir))
      throw const FileSystemException('unsafe_staging');
    _active.add(id);
    return dir;
  });

  void releaseStaging(String id) => _active.remove(id);

  Future<void> clearStaging(String id, {bool finished = false}) =>
      _serial(() async {
        if (!_transferPattern.hasMatch(id))
          throw const FormatException('media_id');
        if (finished) releaseStaging(id);
        if (_active.contains(id) || !await _directory(_temporary)) return;
        final dir = _stage(id);
        if (!await _directory(dir)) return;
        if (!await _safeContents(dir))
          throw const FileSystemException('unsafe_staging');
        await dir.delete(recursive: true);
      });

  /// Transfer workspace only; these bytes are not reclaimable cache. Measure
  /// files individually because an active producer may still be writing them.
  Future<int> stagingBytes() => _serial(() async {
    if (!await _directory(_temporary)) return 0;
    var total = 0;
    await for (final dir in _temporary.list(followLinks: false)) {
      if (dir is! Directory) continue;
      final id = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!_transferPattern.hasMatch(id)) continue;
      await for (final item in dir.list(recursive: true, followLinks: false)) {
        if (item is! File) continue;
        final stat = await item.stat();
        if (stat.type == FileSystemEntityType.file) total += stat.size;
      }
    }
    return total;
  });

  /// Sweep only transfer-owned directories inactive for a full day. A durable
  /// outbox item remains protected across restarts, even if paused for longer.
  Future<void> sweepStaging({
    required Set<String> protectedIds,
    Duration inactiveFor = const Duration(days: 1),
  }) => _serial(() async {
    if (!await _directory(_temporary)) return;
    final before = DateTime.now().subtract(inactiveFor);
    await for (final dir in _temporary.list(followLinks: false)) {
      if (dir is! Directory) continue;
      final id = dir.uri.pathSegments.where((s) => s.isNotEmpty).last;
      if (!_transferPattern.hasMatch(id) ||
          _active.contains(id) ||
          protectedIds.contains(id) ||
          !await _safeContents(dir, before: before)) {
        continue;
      }
      await dir.delete(recursive: true);
    }
  });
}
