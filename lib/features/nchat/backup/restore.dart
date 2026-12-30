import 'dart:io';

import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:path_provider/path_provider.dart';

import '../media/local_media.dart';
import '../media/reference.dart';
import '../settings/appearance/appearance_config.dart';
import '../settings/appearance/gallery.dart';
import '../settings/storage/cache.dart';
import '../settings/storage/downloads.dart';
import '../settings/storage/usage.dart';
import 'archive.dart';
import 'chat_data.dart';
import 'codec.dart';
import 'drive.dart';

class BackupRestore {
  BackupRestore(this.archive, this.chats, this.progress);
  final BackupArchive archive;
  final BackupChats chats;
  final void Function(bool media, double fraction) progress;
  String get owner => chats.owner;
  bool skipped = false;

  static Future<Directory> _directory(String owner) async {
    final root = await getTemporaryDirectory();
    return Directory('${root.path}/nchat-restore-${cacheDigest(owner)}');
  }

  static Future<void> clean(String owner) async {
    final dir = await _directory(owner);
    if (await FileSystemEntity.isLink(dir.path)) throw invalidBackup;
    if (await dir.exists()) await dir.delete(recursive: true);
  }

  Future<void> _stage(
    BackupFile file,
    Future<void> Function(File) accept, {
    void Function(int)? advance,
  }) async {
    final dir = await _directory(owner);
    if (await FileSystemEntity.isLink(dir.path)) throw invalidBackup;
    await dir.create(recursive: true);
    final stage = File('${dir.path}/${file.digest}');
    if (await stage.exists()) await stage.delete();
    try {
      final free = await NChatUsage.instance.availableSpace();
      if (free != null && free < file.size * 2)
        throw const BackupFailure(BackupIssue.storage);
      await archive.download(file, stage, progress: advance);
      await chats.check();
      chats.guard();
      await accept(stage);
    } finally {
      if (await stage.exists()) await stage.delete();
    }
  }

  Future<void> _wallpaper(BackupItem item) async {
    final file = await GalleryWallpaper.file(item.id, owner);
    if (file == null || await FileSystemEntity.isLink(file.path))
      throw invalidBackup;
    if (await file.exists() && await fileChecksum(file) == item.file.digest)
      return;
    await _stage(item.file, (source) async {
      await file.parent.create(recursive: true);
      if (await FileSystemEntity.isLink(file.parent.path)) throw invalidBackup;
      chats.guard();
      await source.rename(file.path);
    });
  }

  Future<void> _cached(
    BackupItem item,
    ChatMessage message,
    ChatCache cache,
    void Function(int) advance,
  ) async {
    final downloads = NChatDownloads.instance;
    final task = downloads.task(item.room, message);
    final target = cache.file(task.record);
    if (task.record.id != item.id || await FileSystemEntity.isLink(target.path))
      throw invalidBackup;
    if (await task.cached != null || downloads.active(item.id)) {
      advance(item.file.size);
      return;
    }
    await _stage(item.file, (source) async {
      await cache.prepare();
      if (await target.exists() || downloads.active(item.id)) return;
      chats.guard();
      await source.rename(target.path);
      await cache.register(task.record, null);
      await task.cached;
    }, advance: advance);
  }

  Future<void> _media(
    BackupItem item,
    Conversation room,
    LocalMedia vault,
    ChatCache cache,
    void Function(int) advance,
  ) async {
    final message = await chats.verify(room, item.message);
    if (message == null || message.expiresAt != null) {
      skipped = true;
      advance(item.file.size);
      return;
    }
    if (item.kind == BackupKind.cached) {
      if (NChatDownloads.cacheId(owner, item.room, message) != item.id) {
        skipped = true;
        advance(item.file.size);
        return;
      }
      await _cached(item, message, cache, advance);
      return;
    }
    if (mediaIdOf(message.mediaUrl) != item.id ||
        item.sent != (message.senderId == owner))
      throw invalidBackup;
    final existing = await vault.entry(item.id);
    if (existing != null) {
      if (existing.checksum != item.file.digest ||
          existing.room != room.id ||
          existing.messageId != item.message) {
        skipped = true;
      }
      advance(item.file.size);
      return;
    }
    await _stage(item.file, (source) async {
      final latest = await chats.verify(room, item.message);
      await chats.check();
      if (latest == null || latest.expiresAt != null ||
          mediaIdOf(latest.mediaUrl) != item.id) {
        skipped = true;
        return;
      }
      await vault.persist(
        room: item.room,
        id: item.id,
        messageId: item.message,
        source: source,
        metadata: chatProjection(latest),
        checksum: item.file.digest,
        sent: item.sent,
        restored: true,
        created: DateTime.fromMicrosecondsSinceEpoch(item.created),
      );
    }, advance: advance);
  }

  Future<void> restore(BackupVersion version, {String? only}) async {
    if (archive.drive.owner != owner || !archive.versions.contains(version))
      throw accountChanged;
    await chats.check();
    final rooms = await chats.conversations();
    final vault = await LocalMedia.open(owner);
    final cache = await NChatDownloads.instance.cacheFor(owner);
    final box = await appBox();
    final total = only == null
        ? version.size
        : version.items.firstWhere((item) => item.id == only).file.size;
    var done = 0;
    var media = false;
    void advance(int bytes) {
      done += bytes;
      if (total > 0) progress(media, done / total);
    }

    if (only == null) {
      final preferences = <String, Data>{};
      final walls = <String, BackupItem>{};
      for (final item in version.items) {
        if (item.media) continue;
        await chats.check();
        if (item.room.isNotEmpty && !rooms.containsKey(item.room)) {
          skipped = true;
        } else if (item.kind == BackupKind.chat) {
          final page = await decodePage(await archive.bytes(item.file));
          await chats.check();
          if (!await chats.restorePage(rooms[item.room]!, page, box))
            skipped = true;
        } else if (item.kind == BackupKind.preferences) {
          final patch = await decodePage(await archive.bytes(item.file));
          if (patch is! Data) throw invalidBackup;
          preferences[item.room] = patch;
        } else if (item.kind == BackupKind.wallpaper) {
          walls[item.id] = item;
          continue;
        }
        advance(item.file.size);
      }
      for (final wall in walls.values) {
        await _wallpaper(wall);
        advance(wall.file.size);
      }
      for (final entry in preferences.entries) {
        await chats.check();
        for (final key in AppearanceConfig.localKeys) {
          if (!walls.containsKey(entry.value[key])) entry.value.remove(key);
        }
        await chats.applyPreferences(
          entry.key.isEmpty ? null : entry.key,
          entry.value,
        );
      }
    }
    media = true;
    advance(0);
    for (final item in version.items) {
      if (!item.media || (only != null && item.id != only)) continue;
      await chats.check();
      final room = rooms[item.room];
      if (room == null) {
        skipped = true;
        advance(item.file.size);
        continue;
      }
      await _media(item, room, vault, cache, advance);
    }
    if (only != null && skipped) throw const BackupFailure(BackupIssue.missing);
  }
}
