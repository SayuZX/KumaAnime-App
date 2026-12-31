import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../reference.dart';

/// Separate from the vault, its deduplication index, and durable transfers.
/// On the first media session after a process death, remove any incomplete
/// decryption (including the cipher worker's private output directory).
abstract final class OnceWorkspace {
  static Future<Directory>? _ready;
  static const outbox = 'nchat_outbox_once';

  /// Run once, before the first write in this process. Include queued items
  /// from every account, even if an iOS sandbox moved since the last launch.
  static Future<void> recoverOutbox(
    Directory support,
    Iterable<Map> rows,
  ) async {
    final root = Directory('${support.path}/$outbox');
    if (!await root.exists() || await FileSystemEntity.isLink(root.path))
      return;
    final protected = <String>{};
    for (final row in rows) {
      if (row case {
        'body': {'senderId': String owner},
        'room': String room,
        'id': String id,
      }) {
        protected.add(attachmentId(owner, room, id));
      } else {
        return;
      }
    }
    final locator = RegExp(r'^[0-9a-f]{32}$');
    final source = RegExp(r'^source(?:\.[A-Za-z0-9]{1,10})?(?:\.partial)?$');
    await for (final directory in root.list(followLinks: false)) {
      if (directory is! Directory) continue;
      final id = directory.uri.pathSegments.lastWhere((s) => s.isNotEmpty);
      if (!locator.hasMatch(id) || protected.contains(id)) continue;
      var empty = true;
      await for (final item in directory.list(followLinks: false)) {
        if (item is File && source.hasMatch(item.uri.pathSegments.last)) {
          await item.delete();
        } else {
          empty = false;
        }
      }
      if (empty) await directory.delete();
    }
  }

  static Future<Directory> initialize() => _ready ??= _open();

  static Future<Directory> _open() async {
    try {
      final cache = await getApplicationCacheDirectory();
      final root = Directory('${cache.path}/nchat-once');
      if (await FileSystemEntity.isLink(root.path)) {
        throw const FileSystemException('unsafe_view_once_directory');
      }
      await root.create(recursive: true);
      await for (final child in root.list(followLinks: false)) {
        await child.delete(recursive: true);
      }
      return root;
    } on Object {
      _ready = null;
      rethrow;
    }
  }

  static Future<Directory> create() async {
    final root = await initialize();
    await root.create(recursive: true);
    if (await FileSystemEntity.isLink(root.path)) {
      throw const FileSystemException('unsafe_view_once_directory');
    }
    return root.createTemp('media-');
  }

  static Future<void> remove(Directory directory) async {
    final root = await initialize();
    if (directory.parent.path != root.path ||
        await FileSystemEntity.isLink(root.path)) {
      throw const FileSystemException('unsafe_view_once_directory');
    }
    if (await directory.exists()) await directory.delete(recursive: true);
  }
}
