import 'dart:io';

import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

import '../media/local_media.dart';
import '../media/reference.dart';
import '../repositories/conversation_cache.dart';
import '../settings/appearance/appearance_config.dart';
import '../settings/appearance/gallery.dart';
import '../settings/storage/cache.dart';
import '../settings/storage/downloads.dart';
import '../settings/storage/inventory.dart' show logicalBytes;
import '../settings/storage/media_policy.dart' show mediaCategory;
import 'archive.dart';
import 'chat_data.dart';
import 'drive.dart';
import 'policy.dart';

class BackupInventory {
  BackupInventory._(
    this.owner,
    this.vault,
    this.cache,
    this.media,
    this.legacy,
    this.wallpapers,
    this.estimate,
  );
  final String owner;
  final LocalMedia vault;
  final ChatCache cache;
  final Map<String, MediaEntry> media;
  final Map<String, CacheFile> legacy;
  final Map<String, File> wallpapers;
  final int estimate;

  static Future<BackupInventory> load(
    BackupChats chats,
    BackupPolicy policy,
  ) async {
    final owner = chats.owner;
    final box = await appBox();
    final vault = await LocalMedia.open(owner);
    final cache = await NChatDownloads.instance.cacheFor(owner);
    final media = <String, MediaEntry>{};
    final legacy = <String, CacheFile>{};
    final wallpapers = <String, File>{};
    var size = 0;
    if (policy.includeMedia) {
      final seen = <String>{};
      for (final entry in await vault.entries()) {
        if (entry.messageId.isEmpty) continue;
        final message = ChatMessage.fromMap(entry.metadata, entry.messageId);
        if (message.extras['viewOnce'] == true ||
            message.deleted ||
            message.isHiddenFor(owner) ||
            message.expiresAt != null ||
            !policy.allows(mediaCategory(message)))
          continue;
        media[entry.id] = entry;
        if (seen.add(entry.checksum)) size += entry.size;
      }
      for (final cached in await cache.scan()) {
        if (cached.partial ||
            cached.size == 0 ||
            !policy.allows(cached.category))
          continue;
        legacy[cached.record.id] = cached;
        size += cached.size;
      }
    }
    final rooms = ConversationCache()
        .read(box, owner)
        .where(
          (room) =>
              room.participants.contains(owner) && !room.isHiddenFor(owner),
        )
        .toList();
    for (final room in <Conversation?>[null, ...rooms]) {
      if (room != null)
        size += logicalBytes(box.get('chat_cache_${room.id}:$owner'));
      final prefs = chats.preferences(room?.id, policy);
      size += logicalBytes(prefs);
      for (final key in AppearanceConfig.localKeys) {
        final filename = prefs[key];
        if (filename is! String || wallpapers.containsKey(filename)) continue;
        final file = await GalleryWallpaper.file(filename, owner);
        if (file != null &&
            await file.exists() &&
            !await FileSystemEntity.isLink(file.path)) {
          wallpapers[filename] = file;
          size += await file.length();
        }
      }
    }
    chats.guard();
    return BackupInventory._(
      owner,
      vault,
      cache,
      media,
      legacy,
      wallpapers,
      size,
    );
  }
}

class BackupExport {
  BackupExport(
    this.archive,
    this.policy,
    this.chats,
    this.local,
    this.progress,
  );
  final BackupArchive archive;
  final BackupPolicy policy;
  final BackupChats chats;
  final BackupInventory local;
  final void Function(double fraction) progress;
  final _items = <BackupItem>[];
  final _attachments = <String, (String, ChatMessage)>{};
  final _usedWallpapers = <String>{};

  Future<void> _preferences(String? room) async {
    final prefs = chats.preferences(room, policy);
    for (final key in AppearanceConfig.localKeys) {
      final filename = prefs[key];
      if (filename is! String || !local.wallpapers.containsKey(filename)) {
        prefs.remove(key);
      } else {
        _usedWallpapers.add(filename);
      }
    }
    if (prefs.isEmpty) return;
    final file = await archive.storePage(prefs);
    _items.add(
      BackupItem(BackupKind.preferences, room ?? '', 'settings', file),
    );
  }

  Future<List<BackupItem>> collect() async {
    final rooms = await chats.conversations();
    await _preferences(null);
    var complete = 0;
    for (final room in rooms.values) {
      var page = 0;
      await for (final messages in chats.pages(room)) {
        final file = await archive.storePage(
          messages.map(chatProjection).toList(),
        );
        _items.add(BackupItem(BackupKind.chat, room.id, '${page++}', file));
        if (!policy.includeMedia) continue;
        for (final message in messages) {
          if (message.mediaUrl.isEmpty ||
              !policy.allows(mediaCategory(message)))
            continue;
          final id = mediaIdOf(message.mediaUrl);
          if (id != null) {
            final localEntry = local.media[id];
            if (localEntry?.room == room.id &&
                localEntry?.messageId == message.id) {
              _attachments[id] = (room.id, message);
            }
          } else if (local.legacy.isNotEmpty) {
            final cached = NChatDownloads.cacheId(
              local.owner,
              room.id,
              message,
            );
            if (local.legacy[cached]?.record.room == room.id)
              _attachments[cached] = (room.id, message);
          }
        }
      }
      await _preferences(room.id);
      progress(0.3 * ++complete / rooms.length);
    }
    for (final name in _usedWallpapers) {
      final snapshot = await archive.storeFile(
        local.wallpapers[name]!,
        expected: name.split('.').first,
      );
      _items.add(BackupItem(BackupKind.wallpaper, '', name, snapshot));
    }
    var total = 0;
    for (final id in _attachments.keys) {
      total += local.media[id]?.size ?? local.legacy[id]!.size;
    }
    var done = 0;
    void advance(int bytes) {
      done += bytes;
      if (total > 0) progress(0.3 + 0.69 * done / total);
    }

    for (final attachment in _attachments.entries) {
      await chats.check();
      final id = attachment.key;
      final (room, row) = attachment.value;
      final entry = local.media[id];
      if (entry != null) {
        final file = await local.vault.withEntry(
          entry,
          (source) => archive.storeFile(
            source,
            expected: entry.checksum,
            progress: advance,
          ),
        );
        _items.add(
          BackupItem(
            BackupKind.attachment,
            room,
            id,
            file,
            message: row.id,
            sent: entry.sent,
            created: entry.created.microsecondsSinceEpoch,
          ),
        );
      } else {
        final cache = local.legacy[id]!;
        if (NChatDownloads.instance.active(id)) continue;
        final source = local.cache.file(cache.record);
        if (await FileSystemEntity.isLink(source.path)) throw invalidBackup;
        final file = await archive.storeFile(source, progress: advance);
        _items.add(
          BackupItem(
            BackupKind.cached,
            room,
            id,
            file,
            message: row.id,
            created: cache.modified.microsecondsSinceEpoch,
          ),
        );
      }
    }
    return _items;
  }
}
