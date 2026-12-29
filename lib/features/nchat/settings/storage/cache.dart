import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:path_provider/path_provider.dart';

import 'media_policy.dart';

String cacheDigest(String value) =>
    sha256.convert(utf8.encode(value)).toString();

class CacheRecord {
  const CacheRecord({
    required this.room,
    required this.id,
    required this.extension,
    required this.name,
    required this.category,
    this.validator,
  });
  final String room;
  final String id;
  final String extension;
  final String name;
  final CacheCategory category;
  final String? validator;

  static CacheRecord? parse(String id, Object? value) {
    if (value case {
      'room': String room,
      'extension': String ext,
      'name': String name,
      'category': String category,
    }) {
      if (room.isEmpty ||
          !RegExp(r'^[a-f0-9]{64}$').hasMatch(id) ||
          !RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext))
        return null;
      for (final type in CacheCategory.values) {
        if (type.name != category ||
            !type.removable ||
            type == CacheCategory.temporary)
          continue;
        final etag = (value as Map)['etag'];
        return CacheRecord(
          room: room,
          id: id,
          extension: ext,
          name: name,
          category: type,
          validator: etag is String ? etag : null,
        );
      }
    }
    return null;
  }

  Map<String, dynamic> toMap(String? etag) => {
    'room': room,
    'extension': extension,
    'name': name,
    'category': category.name,
    if (etag != null) 'etag': etag,
  };
}

class CacheFile {
  const CacheFile._(
    this._namespace,
    this.record,
    this.size,
    this.modified, {
    required this.partial,
  });
  final String _namespace;
  final CacheRecord record;
  final int size;
  final DateTime modified;
  final bool partial;
  CacheCategory get category =>
      partial ? CacheCategory.temporary : record.category;
}

/// No path supplied by a message or a database row is ever a delete target.
/// Both final and partial files are created exclusively from HTTPS downloads
/// or locally generated previews. Upload queues and user originals live elsewhere.
class ChatCache {
  ChatCache(this.uid, Directory parent, this.box, {bool guest = false})
    : directory = Directory(
        '${parent.path}/${guest ? 'nchat-support-guest-v1' : 'nchat-downloads-v1'}/${cacheDigest(uid)}',
      ),
      prefix =
          '${guest ? 'nchat_support_guest_v1' : 'nchat_download_v1'}:${cacheDigest(uid)}:';

  final String uid;
  final Directory directory;
  final String prefix;
  final Box box;

  static Future<ChatCache> open(String uid, {bool guest = false}) async {
    final name = HiveBox.kumaanime.boxName;
    final box = Hive.isBoxOpen(name)
        ? Hive.box(name)
        : await Hive.openBox(name);
    return ChatCache(uid, await getTemporaryDirectory(), box, guest: guest);
  }

  Future<void> prepare() async {
    await directory.create(recursive: true);
    if (await FileSystemEntity.isLink(directory.path) ||
        await FileSystemEntity.isLink(directory.parent.path)) {
      throw const FileSystemException('Invalid download directory');
    }
  }

  File file(CacheRecord record, {bool partial = false}) => File(
    '${directory.path}/${record.id}.${record.extension}${partial ? '.part' : ''}',
  );

  Future<void> register(CacheRecord record, String? etag) =>
      box.put('$prefix${record.id}', record.toMap(etag));

  CacheRecord? get(String id) => CacheRecord.parse(id, box.get('$prefix$id'));

  Future<List<CacheFile>> scan({String? room}) async {
    if (!await directory.exists()) return const [];
    await prepare();
    final result = <CacheFile>[];
    await for (final entry in directory.list(followLinks: false)) {
      if (entry is! File) continue;
      final leaf = entry.uri.pathSegments.last;
      final dot = leaf.indexOf('.');
      if (dot != 64) continue;
      final record = get(leaf.substring(0, dot));
      if (record == null || (room != null && record.room != room)) continue;
      final partial = leaf.endsWith('.part');
      if (entry.path != file(record, partial: partial).path) continue;
      final stat = await entry.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      result.add(
        CacheFile._(
          directory.path,
          record,
          stat.size,
          stat.modified,
          partial: partial,
        ),
      );
    }
    return result;
  }

  Future<bool> remove(
    CacheFile item, {
    required bool Function() allowed,
  }) async {
    if (item._namespace != directory.path || !allowed()) return false;
    final record = get(item.record.id);
    if (record == null ||
        record.room != item.record.room ||
        record.extension != item.record.extension ||
        record.category != item.record.category ||
        record.validator != item.record.validator ||
        !record.category.removable)
      return false;
    await prepare();
    final target = file(record, partial: item.partial);
    if (await FileSystemEntity.isLink(target.path)) return false;
    final stat = await target.stat();
    if (!allowed() ||
        stat.type != FileSystemEntityType.file ||
        stat.size != item.size ||
        stat.modified != item.modified)
      return false;
    await target.delete();
    if (!await file(record, partial: !item.partial).exists() && allowed()) {
      await box.delete('$prefix${record.id}');
    }
    return true;
  }

  Future<void> forgetEvicted(
    List<CacheFile> items,
    bool Function(String) idle,
  ) async {
    final known = {for (final item in items) item.record.id};
    final candidates = box.keys
        .whereType<String>()
        .where(
          (key) =>
              key.startsWith(prefix) &&
              !known.contains(key.substring(prefix.length)),
        )
        .toList(growable: false);
    for (final key in candidates) {
      final id = key.substring(prefix.length);
      if (!idle(id)) continue;
      final record = get(id);
      if (record == null ||
          await file(record).exists() ||
          await file(record, partial: true).exists())
        continue;
      if (idle(id)) await box.delete(key);
    }
  }

  Future<List<CacheFile>> duplicates(Iterable<CacheFile> files) async {
    final bySize = <int, List<CacheFile>>{};
    for (final item in files) {
      if (item._namespace == directory.path &&
          !item.partial &&
          item.size > 0 &&
          item.category != CacheCategory.thumbnails) {
        (bySize[item.size] ??= []).add(item);
      }
    }
    final duplicates = <CacheFile>[];
    for (final matches in bySize.values) {
      if (matches.length < 2) continue;
      matches.sort((a, b) => b.modified.compareTo(a.modified));
      final seen = <Digest>{};
      for (final item in matches) {
        final target = file(item.record);
        if (await FileSystemEntity.isLink(target.path) ||
            !await target.exists())
          continue;
        final hash = await sha256.bind(target.openRead()).single;
        if (!seen.add(hash)) duplicates.add(item);
      }
    }
    return duplicates;
  }
}

List<CacheFile> cleanupPlan(
  Iterable<CacheFile> files, {
  required DateTime now,
  required int limit,
  required int Function(String room) days,
  required bool Function(String id) active,
}) {
  final expired = <CacheFile>[];
  final keep = <CacheFile>[];
  var retained = 0;
  for (final item in files) {
    final age = now.difference(item.modified);
    final lifetime = item.partial ? 1 : days(item.record.room);
    if (active(item.record.id)) {
      retained += item.size;
    } else if (lifetime > 0 && age.inDays >= lifetime) {
      expired.add(item);
    } else {
      retained += item.size;
      keep.add(item);
    }
  }
  if (limit > 0 && retained > limit) {
    keep.sort((a, b) => a.modified.compareTo(b.modified));
    for (final item in keep) {
      if (retained <= limit) break;
      retained -= item.size;
      expired.add(item);
    }
  }
  return expired;
}
