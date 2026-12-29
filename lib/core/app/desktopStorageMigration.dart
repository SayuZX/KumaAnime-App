import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Runs before any settings, account, or cache consumer opens desktop storage.
/// Native secure storage and shared_preferences resolve these directories
/// independently, so changing only the app's path_provider callers is unsafe.
class DesktopStorageMigration {
  DesktopStorageMigration._();

  static const _markerName = '.kumaanime-nova-storage-v1.done';
  static const _markerContents = 'kumaanime-to-nova-storage-v1\n';
  static Future<void>? _initialization;
  static List<_StorageMove> _moves = const [];

  static Future<void> initialize() {
    if (!Platform.isWindows && !Platform.isLinux) return Future<void>.value();
    return _initialization ??= _initialize();
  }

  /// Hive retains its original Documents/kumaanime directory and its values.
  /// Resolve old absolute font/sticker paths without rewriting their records or
  /// falling back to stale files after the user deletes a migrated file.
  static String resolveStoredPath(String storedPath) {
    if (_moves.isEmpty || storedPath.isEmpty) return storedPath;
    final path = File(storedPath).absolute.uri.normalizePath().toFilePath();
    final comparison = Platform.isWindows ? path.toLowerCase() : path;
    for (final move in _moves) {
      if (comparison.startsWith(move.oldPrefixComparison)) {
        return '${move.newPrefix}${path.substring(move.oldPrefix.length)}';
      }
    }
    return storedPath;
  }

  static Future<void> _initialize() async {
    try {
      // The providers use Windows known folders / Linux XDG locations, including
      // redirected profiles. They may create an empty destination directory.
      final support = await getApplicationSupportDirectory();
      final cache = await getApplicationCacheDirectory();
      final legacyName = Platform.isWindows ? 'Kuma Anime' : 'kumaanime';
      final currentNames = Platform.isWindows
          ? const {'Nova'}
          : const {'com.example.kumaanime', 'nova'};
      for (final directory in [support, cache]) {
        if (!currentNames.contains(_name(directory)) ||
            (Platform.isWindows && _name(directory.parent) != 'com.example')) {
          throw FileSystemException(
            'Unexpected desktop storage identity; existing data was not moved',
            directory.path,
          );
        }
      }
      final moves = [
        _StorageMove(Directory(_child(support.parent, legacyName)), support),
        _StorageMove(Directory(_child(cache.parent, legacyName)), cache),
      ];

      // Keep the completion record outside both movable/clearable directories.
      // In particular, logout or a cache clear must never reimport old tokens.
      final marker = File(_child(support.parent, _markerName));
      final lock = File(_child(support.parent, '$_markerName.lock'));
      final existingLock = await _lookup(support.parent, _name(lock));
      if (existingLock != null && existingLock is! File) {
        throw FileSystemException('Unsafe storage migration lock', lock.path);
      }
      final handle = await lock.open(mode: FileMode.append);
      var locked = false;
      try {
        // Non-blocking OS lock: another upgrading instance produces the existing
        // retryable startup error instead of racing its file operations.
        await handle.lock(FileLock.exclusive);
        locked = true;
        if (!await _isComplete(marker)) {
          for (final move in moves) {
            await _moveDirectory(move.source, move.destination);
          }
          await _writeCompletion(marker);
        }
        _moves = moves;
      } finally {
        try {
          if (locked) await handle.unlock();
        } finally {
          await handle.close();
        }
      }
    } catch (error, stack) {
      _initialization = null;
      Error.throwWithStackTrace(
        FileSystemException(
          'Local data could not be prepared. Close other app instances, check '
          'storage access, then retry. No account services were started. $error',
        ),
        stack,
      );
    }
  }

  static Future<bool> _isComplete(File marker) async {
    final entry = await _lookup(marker.parent, _name(marker));
    if (entry == null) return false;
    if (entry is! File || await marker.readAsString() != _markerContents) {
      throw FileSystemException(
          'Invalid storage migration record', marker.path);
    }
    return true;
  }

  static Future<void> _moveDirectory(
    Directory source,
    Directory destination,
  ) async {
    // Enumerate only the immediate parent to distinguish a missing source from
    // inaccessible storage. exists() alone can turn an access error into false.
    final oldEntry = await _lookup(source.parent, _name(source));
    if (oldEntry == null) return;
    if (oldEntry is! Directory) {
      throw FileSystemException('Unsafe legacy storage directory', source.path);
    }
    final newEntry = await _lookup(destination.parent, _name(destination));
    if (newEntry != null && newEntry is! Directory) {
      throw FileSystemException(
          'Unsafe new storage directory', destination.path);
    }

    if (newEntry == null ||
        await destination.list(followLinks: false).isEmpty) {
      try {
        // Only delete a confirmed empty directory, never a user's existing tree.
        if (newEntry != null) await destination.delete();
        await source.rename(destination.path);
        return;
      } on FileSystemException {
        // A rename can be unavailable (permissions, redirected storage, locks).
        // Copy missing files atomically; retain the source as a recovery copy.
      }
    }
    await _copyMissing(source, destination);
  }

  static Future<void> _copyMissing(
    Directory source,
    Directory destination,
  ) async {
    await destination.create(recursive: true);
    final existing = <String, FileSystemEntity>{};
    await for (final entry in destination.list(followLinks: false)) {
      existing[_comparisonName(entry)] = entry;
    }
    await for (final entry in source.list(followLinks: false)) {
      final target = _child(destination, _name(entry));
      final previous = existing[_comparisonName(entry)];
      if (entry is Directory && (previous == null || previous is Directory)) {
        await _copyMissing(entry, Directory(target));
      } else if (entry is File && (previous == null || previous is File)) {
        // A destination file is authoritative, even if the legacy copy is newer.
        // Never combine/rewrite encrypted vaults or preference JSON records.
        if (previous == null) await _copyFile(entry, File(target));
      } else {
        // Never follow links/junctions into unrelated user data, or silently
        // discard an incompatible file/directory collision.
        throw FileSystemException('Conflicting storage entry', target);
      }
    }
  }

  static Future<void> _copyFile(File source, File destination) async {
    final staging = await destination.parent.createTemp('.nova-migration-');
    try {
      final staged = await source.copy(_child(staging, 'data'));
      final handle = await staged.open(mode: FileMode.append);
      try {
        await handle.flush();
      } finally {
        await handle.close();
      }
      // Do not publish a partial file on failure, or replace a destination that
      // appeared while copying. Upgrading processes also hold the OS lock.
      final type =
          await FileSystemEntity.type(destination.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) {
        await staged.rename(destination.path);
      } else if (type != FileSystemEntityType.file) {
        throw FileSystemException(
            'Conflicting storage entry', destination.path);
      }
    } finally {
      // This invocation created this private temporary directory; no legacy or
      // destination user data is deleted during a merge.
      await staging.delete(recursive: true);
    }
  }

  static Future<void> _writeCompletion(File marker) async {
    final staging = await marker.parent.createTemp('.nova-migration-');
    try {
      final staged = File(_child(staging, 'done'));
      await staged.writeAsString(_markerContents, flush: true);
      await staged.rename(marker.path);
    } finally {
      await staging.delete(recursive: true);
    }
  }

  static Future<FileSystemEntity?> _lookup(
    Directory parent,
    String name,
  ) async {
    final comparison = Platform.isWindows ? name.toLowerCase() : name;
    await for (final entry in parent.list(followLinks: false)) {
      if (_comparisonName(entry) == comparison) return entry;
    }
    return null;
  }

  static String _name(FileSystemEntity entity) =>
      entity.uri.pathSegments.lastWhere((part) => part.isNotEmpty);

  static String _comparisonName(FileSystemEntity entity) {
    final name = _name(entity);
    return Platform.isWindows ? name.toLowerCase() : name;
  }

  static String _child(Directory directory, String name) =>
      directory.uri.resolveUri(Uri(pathSegments: [name])).toFilePath();
}

class _StorageMove {
  _StorageMove(this.source, this.destination)
      : oldPrefix = source.absolute.uri.normalizePath().toFilePath(),
        newPrefix = destination.absolute.uri.normalizePath().toFilePath() {
    oldPrefixComparison =
        Platform.isWindows ? oldPrefix.toLowerCase() : oldPrefix;
  }

  final Directory source;
  final Directory destination;
  final String oldPrefix;
  final String newPrefix;
  late final String oldPrefixComparison;
}
