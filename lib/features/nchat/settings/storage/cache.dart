import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/features/nchat/media/services/media_cache_service.dart';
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
    this.revision,
    this.total,
    this.checksum,
    this.pending = false,
  });
  final String room;
  final String id;
  final String extension;
  final String name;
  final CacheCategory category;
  final String? validator;
  final String? revision;
  final int? total;
  final String? checksum;
  final bool pending;

  bool matches(CacheRecord target) =>
      room == target.room &&
      id == target.id &&
      extension == target.extension &&
      name == target.name &&
      (category == target.category ||
          revision == null && category == CacheCategory.documents &&
              attachmentCategory(extension) == target.category) &&
      (revision == null || revision == target.revision);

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
        final fields = value as Map;
        final etag = fields['etag'];
        final revision = fields['revision'];
        final total = fields['total'];
        final checksum = fields['checksum'];
        if (revision != null && revision is! String ||
            total != null && (total is! int || total <= 0) ||
            checksum != null &&
                (checksum is! String || !RegExp(r'^[a-f0-9]{64}$').hasMatch(checksum))) {
          return null;
        }
        return CacheRecord(
          room: room,
          id: id,
          extension: ext,
          name: name,
          category: type,
          validator: etag is String ? etag : null,
          revision: revision as String?,
          total: total as int?,
          checksum: checksum as String?,
          pending: fields['pending'] == true,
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
    if (revision != null) 'revision': revision,
    if (total != null) 'total': total,
    if (checksum != null) 'checksum': checksum,
    if (pending) 'pending': true,
  };
}

class CacheFile {
  const CacheFile._(
    this._namespace,
    this.record,
    this.size,
    this.modified,
    this._changed, {
    required this.partial,
  });
  final String _namespace;
  final CacheRecord record;
  final int size;
  final DateTime modified;
  final DateTime _changed;
  final bool partial;
  CacheCategory get category {
    if (partial || record.pending || record.total != null && size != record.total) {
      return CacheCategory.temporary;
    }
    return record.category == CacheCategory.documents
        ? attachmentCategory(record.extension)
        : record.category;
  }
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
  final _verified = <String, (MediaStamp, String)>{};
  Future<void> _verification = Future.value();

  // A gallery can bind many files in one frame. Keep cold-cache hashing to
  // one streaming isolate per account instead of spawning one per tile.
  Future<String?> _checksum(File file, MediaStamp stamp, CacheRecord record) async {
    final previous = _verification;
    final done = Completer<void>();
    _verification = done.future;
    await previous;
    try {
      if (!_matchesIndex(record)) return null;
      return await mediaChecksum(
        file.path,
        stamp.size,
        video: record.category == CacheCategory.videos ||
            record.category == CacheCategory.documents &&
                attachmentCategory(record.extension) == CacheCategory.videos,
      );
    } finally {
      done.complete();
    }
  }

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

  Future<void> beginTransfer(CacheRecord record, String? tag, int total) async {
    final old = get(record.id);
    if (old != null && old.extension != record.extension) {
      if (old.room != record.room) {
        throw const FileSystemException('Conflicting media transfer');
      }
      // A corrected file extension moves both paths out of the new index.
      for (final partial in [false, true]) {
        final stale = file(old, partial: partial);
        if (await FileSystemEntity.type(stale.path, followLinks: false) ==
            FileSystemEntityType.file) {
          await stale.delete();
        }
      }
    }
    _verified.remove(record.id);
    await box.put('$prefix${record.id}', {
      ...record.toMap(tag),
      'pending': true,
      if (total > 0) 'total': total,
    });
  }

  void _remember(String id, MediaStamp stamp, String digest) {
    if (_verified.length >= 256) _verified.remove(_verified.keys.first);
    _verified[id] = (stamp, digest);
  }

  /// Verify a legacy or Drive-restored copy on first use. Reuse the result
  /// only while both the content stamp and the indexed checksum still match.
  Future<File?> verified(CacheRecord record, {required int expected}) async {
    final old = get(record.id);
    if (old == null || old.pending || !old.matches(record)) return null;
    if (await FileSystemEntity.isLink(directory.path) ||
        await FileSystemEntity.isLink(directory.parent.path)) return null;
    final local = file(record);
    final stamp = await mediaStamp(local);
    if (stamp == null ||
        expected > 0 && stamp.size != expected ||
        old.total != null && stamp.size != old.total ||
        !_matchesIndex(old)) {
      return null;
    }
    if (record.category == CacheCategory.thumbnails) {
      return stamp.size <= 5 * mib ? local : null;
    }
    if (_verified[record.id] != (stamp, old.checksum)) {
      final digest = await _checksum(local, stamp, old);
      if (digest == null ||
          old.checksum != null && digest != old.checksum ||
          await mediaStamp(local) != stamp ||
          !_matchesIndex(old)) {
        return null;
      }
      if (old.checksum == null) {
        try {
          await box.put('$prefix${record.id}', {
            ...record.toMap(old.validator),
            'total': stamp.size,
            'checksum': digest,
          });
        } on FileSystemException {
          // A full volume must not block replay of a verified older copy.
          return local;
        }
      }
      _remember(record.id, stamp, digest);
    }
    return local;
  }

  Future<File?> commitTransfer(
    CacheRecord record, {
    required bool Function() allowed,
  }) async {
    final pending = get(record.id);
    if (pending == null || !pending.pending || !pending.matches(record)) {
      return null;
    }
    final part = file(record, partial: true);
    final stamp = await mediaStamp(part);
    if (stamp == null || pending.total != null && pending.total != stamp.size) {
      throw const HttpException('Incomplete file');
    }
    String? digest;
    if (record.category != CacheCategory.thumbnails) {
      digest = await _checksum(part, stamp, pending);
      if (digest == null || await mediaStamp(part) != stamp) {
        throw const HttpException('Invalid media');
      }
    }
    if (!allowed() || !_matchesIndex(pending)) return null;
    // Publish integrity metadata before the atomic rename. A crash immediately
    // after the rename must leave an offline-replayable file, not a pending row.
    await box.put('$prefix${record.id}', {
      ...record.toMap(pending.validator),
      'total': stamp.size,
      if (digest != null) 'checksum': digest,
    });
    if (!allowed()) return null;
    final local = await part.rename(file(record).path);
    final saved = await mediaStamp(local);
    if (saved == null || saved.size != stamp.size || saved.modified != stamp.modified) {
      throw const HttpException('Incomplete cache write');
    }
    if (digest != null) _remember(record.id, saved, digest);
    return local;
  }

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
      final complete = file(record).path;
      final partial = entry.path == '$complete.part';
      if (!partial && entry.path != complete) continue;
      final stat = await entry.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      result.add(
        CacheFile._(
          directory.path,
          record,
          stat.size,
          stat.modified,
          stat.changed,
          partial: partial,
        ),
      );
    }
    return result;
  }

  bool _matchesIndex(CacheRecord measured) {
    final current = get(measured.id);
    return current != null &&
        current.room == measured.room &&
        current.extension == measured.extension &&
        current.category == measured.category &&
        current.name == measured.name &&
        current.validator == measured.validator &&
        current.total == measured.total &&
        current.revision == measured.revision &&
        current.pending == measured.pending &&
        current.checksum == measured.checksum;
  }

  Future<bool> remove(
    CacheFile item, {
    required bool Function() allowed,
  }) async {
    final record = item.record;
    if (item._namespace != directory.path ||
        !record.category.removable ||
        !allowed()) {
      return false;
    }
    await prepare();
    final target = file(record, partial: item.partial);
    if (await FileSystemEntity.isLink(target.path)) return false;
    final stat = await target.stat();
    // Checking the index before the stat would miss a transfer that replaced
    // the record while the file system was responding.
    if (stat.type != FileSystemEntityType.file ||
        stat.size != item.size ||
        stat.modified != item.modified ||
        stat.changed != item._changed ||
        !allowed() ||
        !_matchesIndex(record)) {
      return false;
    }
    try {
      await target.delete();
      if (!item.partial) _verified.remove(record.id);
    } on PathNotFoundException {
      return false;
    }
    if (!await file(record, partial: !item.partial).exists() &&
        !await target.exists() &&
        allowed() &&
        _matchesIndex(record)) {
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
      if (idle(id) && _matchesIndex(record)) await box.delete(key);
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
    if (active(item.record.id) ||
        item.partial && item.record.pending &&
            item.record.validator != null && age.inDays < 1) {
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
