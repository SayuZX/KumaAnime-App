import 'dart:io';
import 'dart:typed_data';

import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../../media/local_media.dart';
import '../controllers/settings.dart';
import 'cache.dart';
import 'downloads.dart';
import 'media_policy.dart';
import 'originals_index.dart';
import 'usage.dart';

/// Hive mixes apps and accounts in one file. Count the logical payload of the
/// scoped keys instead of charging this account for the entire box or its WAL.
int logicalBytes(Object? value) => switch (value) {
  null => 0,
  String s => frameBytes(s),
  bool _ => 1,
  num _ || DateTime _ => 8,
  TypedData data => data.lengthInBytes,
  List list => list.fold<int>(0, (total, v) => total + logicalBytes(v)),
  Map map => map.entries.fold<int>(
    0,
    (total, e) => total + logicalBytes(e.key) + logicalBytes(e.value),
  ),
  _ => 0,
};

String? roomForKey(String key, String uid, {Object? row}) {
  if (uid.isEmpty || uid.contains(':')) return null;
  final index = 'chat_index:$uid:';
  if (key.startsWith(index)) {
    if (row is! Map) return null;
    final id = row['id'];
    return id is String && id.isNotEmpty && key == '$index${cacheDigest(id)}'
        ? id
        : null;
  }
  final board = 'boardRead:$uid:';
  if (key.startsWith(board) && key.length > board.length)
    return key.substring(board.length);
  const messages = 'chat_cache_';
  final suffix = ':$uid';
  if (key.startsWith(messages) &&
      key.endsWith(suffix) &&
      key.length > messages.length + suffix.length) {
    return key.substring(messages.length, key.length - suffix.length);
  }
  return null;
}

int fileBytes(Iterable<CacheFile> files) =>
    files.fold(0, (sum, item) => sum + item.size);

/// A single measured selection. Do not add newly downloaded files between the
/// confirmation sheet and deletion, even if they are in a selected category.
class StorageCleanup {
  StorageCleanup(Iterable<CacheFile> candidates, bool Function(String) active) {
    for (final file in candidates) {
      final category = file.category;
      if (file.size <= 0 || !category.removable || active(file.record.id)) {
        continue;
      }
      files.add(file);
      bytes[category] = (bytes[category] ?? 0) + file.size;
    }
  }

  final files = <CacheFile>[];
  final bytes = <CacheCategory, int>{};
  int get total => bytes.values.fold(0, (a, b) => a + b);

  int selectedBytes(Set<CacheCategory> selection) =>
      selection.fold(0, (sum, category) => sum + (bytes[category] ?? 0));
}

class StorageReport {
  StorageReport(
    this.uid,
    this.room,
    this.files,
    this.available, {
    this.originals,
  }) {
    final index = originals;
    if (index != null) {
      if (index.vault.owner != uid || index.room != room) {
        throw ArgumentError('Media scope mismatch');
      }
      rooms.addAll(index.rooms);
    }
    for (final file in files) {
      _add(file.category, file.size, file.record.room);
    }
  }
  final OriginalsIndex? originals;
  final String uid;
  final String? room;
  final List<CacheFile> files;
  final int? available;
  int sharedDecorations = 0;
  final bytes = <CacheCategory, int>{};
  final rooms = <String, int>{};
  final names = <String, String>{};
  final history = <int, int>{};
  int get total => bytes.values.fold(
    (originals?.total ?? 0) + (originals?.stagingBytes ?? 0),
    (a, b) => a + b,
  );

  static Future<StorageReport> load(String uid, String? room) async {
    final cache = await NChatDownloads.instance.cacheFor(uid);
    final result = StorageReport(
      uid,
      room,
      await cache.scan(room: room),
      await NChatUsage.instance.availableSpace(),
      originals: await OriginalsIndex.load(await LocalMedia.open(uid), room: room),
    );
    if (uid != storageOwner) throw const FileSystemException('Account changed');
    await result._readHive(cache);
    await result._wallpapers();
    if (room == null) await result._sharedCosmetics();
    if (uid != storageOwner) throw const FileSystemException('Account changed');
    await result._history(cache.box);
    if (uid != storageOwner) throw const FileSystemException('Account changed');
    return result;
  }

  Future<int> clear(List<CacheFile> selected) async {
    if (uid != storageOwner) return 0;
    return NChatDownloads.instance.remove(uid, selected, room: room);
  }

  void _add(CacheCategory category, int size, [String? scope]) {
    bytes[category] = (bytes[category] ?? 0) + size;
    if (scope != null) rooms[scope] = (rooms[scope] ?? 0) + size;
  }

  Future<void> _readHive(ChatCache cache) async {
    final box = cache.box;
    final global = {
      'chat_conversations:$uid',
      'nchat_settings_v1:$uid',
      'nchat_account_prefs_$uid',
      'chatDrafts:$uid',
      'chatWallpapers:$uid',
      'chatArchived:$uid',
      'chatMuted:$uid',
      'chatBlocked:$uid',
      'chatPinned:$uid',
      'chatFolders:$uid',
      'chatUnreadMarks:$uid',
      'chatIgnored:$uid',
      'chat_peer_names:$uid',
      NChatUsage.key(uid),
      'nchatSearch:$uid',
      'chatFavorites:$uid',
      'nchat.recent.v1:$uid',
    };
    final peers = box.get('chat_peer_names:$uid');
    void remember(Object? value, [String? id]) {
      if (value is! Map) return;
      final key = id ?? value['id'];
      if (key is! String || (room != null && room != key)) return;
      final nickname = NChatSettings.instance.text('nickname', room: key);
      if (nickname.isNotEmpty) {
        names[key] = nickname;
        return;
      }
      final title = value['name'] ?? value['title'];
      if (title is String && title.trim().isNotEmpty) {
        names[key] = title.trim();
      } else if (peers is Map && value['participants'] is List) {
        for (final peer in value['participants']) {
          if (peer != uid && peers[peer] is String) {
            names[key] = peers[peer];
            break;
          }
        }
      }
    }

    final inbox = box.get('chat_conversations:$uid');
    if (inbox is List) {
      for (final value in inbox) {
        remember(value);
        if (value is Map && value['id'] is String) {
          final id = value['id'] as String;
          if (room == null || room == id)
            _add(CacheCategory.database, logicalBytes(value), id);
        }
      }
    }
    final keys = box.keys
        .whereType<String>()
        .where(
          (k) =>
              global.contains(k) ||
              k.startsWith(cache.prefix) ||
              k.startsWith('chat_index:$uid:') ||
              roomForKey(k, uid) != null,
        )
        .toList();
    var batch = 0;
    for (final key in keys) {
      if (++batch % 24 == 0) await Future<void>.delayed(Duration.zero);
      if (storageOwner != uid)
        throw const FileSystemException('Account changed');
      final value = box.get(key);
      if (key == 'chat_conversations:$uid') {
        if (room == null) _add(CacheCategory.database, frameBytes(key));
        continue;
      }
      final scope = key.startsWith(cache.prefix)
          ? CacheRecord.parse(key.substring(cache.prefix.length), value)?.room
          : roomForKey(key, uid, row: value);
      if (room != null && scope != room) continue;
      if (scope == null && !global.contains(key)) continue;
      if (key.startsWith('chat_index:')) remember(value, scope);
      _add(
        CacheCategory.database,
        logicalBytes(value) + frameBytes(key),
        scope,
      );
    }
  }

  Future<void> _sharedCosmetics() async {
    final root = await getTemporaryDirectory();
    final dir = Directory('${root.path}/nova-cosmetics-v31');
    if (!await dir.exists() || await FileSystemEntity.isLink(dir.path)) return;
    final digest = RegExp(r'^[a-f0-9]{64}$');
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File || !digest.hasMatch(file.uri.pathSegments.last))
        continue;
      final stat = await file.stat();
      if (stat.type == FileSystemEntityType.file)
        sharedDecorations += stat.size;
    }
  }

  Future<void> _wallpapers() async {
    if (uid.contains('/') || uid.contains('\\') || uid == '.' || uid == '..')
      return;
    final root = await getApplicationSupportDirectory();
    final directory = Directory('${root.path}/nchat-wallpapers/$uid');
    if (!await directory.exists() ||
        await FileSystemEntity.isLink(directory.path))
      return;
    final current = room == null
        ? null
        : {
            for (final key in ['galleryPath', 'galleryDarkPath'])
              NChatSettings.instance.text(key, room: room),
          };
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File || !entry.path.toLowerCase().endsWith('.jpg'))
        continue;
      if (current != null && !current.contains(entry.uri.pathSegments.last))
        continue;
      final stat = await entry.stat();
      if (stat.type == FileSystemEntityType.file)
        _add(CacheCategory.wallpapers, stat.size);
    }
  }

  Future<void> _history(Box box) async {
    final key =
        'nchat_disk_history:${cacheDigest(uid)}:${room == null ? 'account' : cacheDigest(room!)}';
    final saved = box.get(key);
    if (saved is Map) {
      for (final item in saved.entries) {
        if (item.key is int && item.value is int)
          history[item.key] = item.value;
      }
    }
    final today = localDay(DateTime.now());
    history.removeWhere((day, _) => day < today - 29);
    if (history[today] != total) {
      history[today] = total;
      await box.put(key, history);
    }
  }
}
