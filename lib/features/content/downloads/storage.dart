import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:path_provider/path_provider.dart';

import '../content.dart';
import 'permission.dart';

enum DownloadState { queued, running, paused, failed, saved, removing }

class DownloadEntry extends ChangeNotifier {
  DownloadEntry(
    this.item,
    this.unit,
    this.updated, {
    this.height,
    this.sourceId,
  });
  final ContentItem item;
  ContentUnit unit;
  final int? height;
  final String? sourceId;
  late final String key = downloadKey([item.id, unit.id]);
  DateTime updated;
  DownloadState state = DownloadState.queued;
  DownloadProblem? problem;
  String? fingerprint;
  DateTime? expiresAt;
  List<ContentData> credits = const [];
  List<int> sizes = const [];
  int bytes = 0;
  int total = 0;
  double? progress;
  int? seconds;
  int? rate;

  bool get saved => state == DownloadState.saved;
  bool expired(DateTime now) => expiresAt?.isAfter(now) == false;
  DateTime? cleanupDeadline(int retentionDays) =>
      state == DownloadState.failed && retentionDays > 0
      ? earlier(expiresAt, updated.add(Duration(days: retentionDays)))
      : expiresAt;
  void changed() => notifyListeners();

  String formatAt(int index) =>
      item.readable ? 'image' : credits[index]['format'] as String;

  String encode() => jsonEncode({
    'item': item.data,
    'unit': unit.data,
    'state': state.name,
    'updated': updated.millisecondsSinceEpoch,
    'height': ?height,
    'source': ?sourceId,
    'problem': ?problem?.name,
    'expires': ?expiresAt?.millisecondsSinceEpoch,
    'fingerprint': ?fingerprint,
    'credits': credits,
    'sizes': sizes,
    'bytes': bytes,
    'total': total,
  });

  static DownloadEntry? parse(String key, Object? raw) {
    if (raw is! String) return null;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return null;
    }
    if (decoded case {
      'item': ContentData itemData,
      'unit': ContentData unitData,
      'state': String name,
      'updated': int time,
      'credits': List credits,
      'sizes': List sizes,
      'bytes': int bytes,
      'total': int total,
    }) {
      final data = decoded;
      final height = data['height'];
      final sourceId = data['source'];
      final fingerprint = data['fingerprint'];
      final item = ContentItem.fromMap(itemData);
      final unit = ContentUnit.fromMap(unitData);
      final expires = data['expires'];
      final state = DownloadState.values
          .where((s) => s.name == name)
          .firstOrNull;
      if (!ContentKind.values.any((k) => k.name == itemData['kind']) ||
          item.provider.isEmpty ||
          !item.id.startsWith('${item.provider}:') ||
          unit.id.isEmpty ||
          item.provider != unit.provider ||
          time <= 0 ||
          time > 8640000000000000 ||
          state == null ||
          (expires != null &&
              (expires is! int ||
                  expires <= 0 ||
                  expires > 8640000000000000)) ||
          credits.any((e) => e is! ContentData) ||
          sizes.any((n) => n is! int || n < 0))
        return null;
      final entry =
          DownloadEntry(
              offlineItem(item),
              offlineUnit(unit),
              DateTime.fromMillisecondsSinceEpoch(time),
              height: height is int ? height : null,
              sourceId: sourceId is String ? sourceId : null,
            )
            ..state = state == DownloadState.running
                ? DownloadState.queued
                : state
            ..problem = DownloadProblem.values
                .where((v) => v.name == data['problem'])
                .firstOrNull
            ..expiresAt = expires is int
                ? DateTime.fromMillisecondsSinceEpoch(expires)
                : null
            ..credits = credits.cast<ContentData>()
            ..sizes = sizes.cast<int>()
            ..bytes = bytes
            ..total = total
            ..fingerprint = fingerprint is String ? fingerprint : null;
      if (entry.key != key) return null;
      if (entry.saved && !entry.validGrant) return null;
      return entry;
    }
    return null;
  }

  bool get validGrant {
    if (unit.license.isEmpty ||
        fingerprint == null ||
        sizes.isEmpty ||
        sizes.first <= 0 ||
        bytes != sizes.fold<int>(0, (a, b) => a + b))
      return false;
    if (item.readable) {
      if (!unit.downloadable || credits.isNotEmpty || sizes.contains(0))
        return false;
      if (unit.integer('pageCount') != sizes.length) return false;
    } else if (credits.length != sizes.length) {
      return false;
    }
    bool includes(DateTime? end, Object? raw) =>
        raw == null ||
        end != null && expiresAt != null && !expiresAt!.isAfter(end);
    for (var i = 0; i < credits.length; i++) {
      final source = ContentSource.fromMap(credits[i]);
      if (!source.downloadable ||
          source.license.isEmpty ||
          (i == 0
              ? source.provider != item.provider ||
                    !videoFormats.contains(source.format)
              : !captionFormats.contains(source.format)) ||
          !includes(source.expiresAt, source.data['expiresAt']) ||
          !includes(source.offlineExpiresAt, source.data['offlineExpiresAt']))
        return false;
    }
    return includes(unit.expiresAt, unit.data['expiresAt']) &&
        includes(unit.offlineExpiresAt, unit.data['offlineExpiresAt']);
  }
}

/// All paths are derived from the active account, catalog IDs and numeric
/// positions. The index contains no absolute paths or media URLs.
class DownloadStore {
  DownloadStore(this.box, Directory support, String owner)
    : root = Directory('${support.path}/nova-offline-v1/${downloadKey(owner)}');
  final Box box;
  final Directory root;
  static const settingsKey = 'settings';
  static final _validKey = RegExp(r'^[0-9a-f]{64}$');
  static final _managed = RegExp(
    r'^\d+\.(?:image|mp4|webm|srt|vtt|ass|ssa)(?:\.part|\.validator)?$',
  );

  static Future<DownloadStore> open(String owner) async {
    final support = await getApplicationSupportDirectory();
    final box = await Hive.openBox('nova_dl_${downloadKey(owner)}');
    return DownloadStore(box, support, owner);
  }

  Directory directory(DownloadEntry entry) =>
      Directory('${root.path}/${entry.key}');
  File asset(DownloadEntry entry, int index) =>
      File('${directory(entry).path}/$index.${entry.formatAt(index)}');
  Future<void> save(DownloadEntry entry) => box.put(entry.key, entry.encode());

  Future<void> _check(Directory folder) async {
    if (await FileSystemEntity.isLink(root.parent.path) ||
        await FileSystemEntity.isLink(root.path) ||
        await FileSystemEntity.isLink(folder.path)) {
      throw const FileSystemException('Invalid offline directory');
    }
  }

  Future<void> prepare(DownloadEntry entry) async {
    final folder = directory(entry);
    await _check(folder);
    await folder.create(recursive: true);
  }

  Future<int> measure(DownloadEntry entry) async {
    final folder = directory(entry);
    await _check(folder);
    if (!await folder.exists()) return 0;
    var bytes = 0;
    await for (final file in folder.list(followLinks: false)) {
      if (file is File &&
          _managed.hasMatch(file.uri.pathSegments.last) &&
          !file.path.endsWith('.validator'))
        bytes += await file.length();
    }
    return bytes;
  }

  Future<void> _clear(Directory folder) async {
    await _check(folder);
    if (!await folder.exists()) return;
    var unknown = false;
    await for (final file in folder.list(followLinks: false)) {
      if (file is File && _managed.hasMatch(file.uri.pathSegments.last)) {
        await file.delete();
      } else {
        unknown = true;
      }
    }
    if (!unknown) await folder.delete();
  }

  Future<void> clear(DownloadEntry entry) => _clear(directory(entry));

  Future<void> remove(DownloadEntry entry) async {
    await clear(entry);
    await box.delete(entry.key);
  }

  Future<List<DownloadEntry>> restore(DateTime now, int retentionDays) async {
    final entries = <DownloadEntry>[];
    for (final key
        in box.keys
            .whereType<String>()
            .where(_validKey.hasMatch)
            .toList(growable: false)) {
      final entry = DownloadEntry.parse(key, box.get(key));
      if (entry == null) continue;
      if (entry.state == DownloadState.removing ||
          entry.cleanupDeadline(retentionDays)?.isAfter(now) == false) {
        await _clear(Directory('${root.path}/$key'));
        await box.delete(key);
        continue;
      }
      if (!entry.saved) entry.bytes = await measure(entry);
      entries.add(entry);
    }
    entries.sort((a, b) => a.updated.compareTo(b.updated));
    return entries;
  }

  Future<ContentUnit?> local(DownloadEntry entry) async {
    if (!entry.saved || !entry.validGrant) return null;
    await _check(directory(entry));
    final urls = <String>[];
    for (var i = 0; i < entry.sizes.length; i++) {
      final file = asset(entry, i);
      if (entry.sizes[i] == 0) {
        urls.add('');
        continue;
      }
      if (await FileSystemEntity.isLink(file.path) ||
          !await file.exists() ||
          await file.length() != entry.sizes[i]) {
        if (entry.item.readable || i == 0) return null;
        urls.add('');
        continue;
      }
      urls.add(file.uri.toString());
    }
    final until = entry.expiresAt?.millisecondsSinceEpoch;
    return ContentUnit.fromMap({
      ...entry.unit.data,
      'offline': true,
      'expiresAt': ?until,
      'offlineExpiresAt': ?until,
      if (entry.item.readable)
        'pages': urls
      else
        'sources': [
          {
            ...entry.credits.first,
            'url': urls.first,
            'expiresAt': ?until,
            'offlineExpiresAt': ?until,
            'subtitles': [
              for (var i = 1; i < urls.length; i++)
                if (urls[i].isNotEmpty) {...entry.credits[i], 'url': urls[i]},
            ],
          },
        ],
    });
  }
}
