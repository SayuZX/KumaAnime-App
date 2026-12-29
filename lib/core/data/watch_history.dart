import 'dart:collection';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/data/watch_history_entry.dart';

export 'watch_history_entry.dart';

/// Device-scoped. Neither credentials nor the current catalog select a box.
class WatchHistory {
  static final instance = WatchHistory();
  static final _key = HiveKey.watching.name;
  static const _imported = 'nova.episodeProgress.imported.v1';
  final revision = ValueNotifier<int>(0);
  List? _raw;
  List<WatchHistoryEntry> _recent = const [];
  Map<String, WatchHistoryEntry> _byKey = const {};
  Future<void>? _migrating;

  static String catalogKey(int id) => WatchHistoryEntry.identity(id, '');
  static String sourceKey(String contentId) =>
      WatchHistoryEntry.identity(0, '', contentId);

  // Provider aliases can exceed Hive's key length and contain non-ASCII text.
  String _progressKey(String key) =>
      'nova.episodes.${sha256.convert(utf8.encode(key))}';

  static Map<int, double> _percentages(Object? saved) {
    final result = <int, double>{};
    if (saved is! Map) return result;
    saved.forEach((slot, value) {
      final number = slot is int ? slot : int.tryParse('$slot');
      final percent = value is num
          ? value.toDouble()
          : double.tryParse('$value');
      if (number != null && number > 0 && percent != null && percent.isFinite) {
        result[number] = percent.clamp(0.0, 100.0);
      }
    });
    return result;
  }

  /// Copy old checkpoints before the source preference LRU can evict them.
  /// An interrupted import can be repeated without replacing newer positions.
  Future<void> importLegacyProgress() async {
    final box = await appBox();
    if (box.get(_imported) == true) return;
    await (_migrating ??= _import(box).whenComplete(() => _migrating = null));
  }

  Future<void> _import(Box box) async {
    final name = HiveBox.animeInfo.boxName;
    if (!Hive.isBoxOpen(name) && !await Hive.boxExists(name)) {
      await box.put(_imported, true);
      return;
    }
    final original = await appBox(HiveBox.animeInfo);
    final records = original.get(HiveKey.animeSpecificPreference.name);
    final changes = <String, dynamic>{};
    if (records is Map) {
      for (final entry in records.entries) {
        final id = int.tryParse('${entry.key}');
        if (id == null || id <= 0 || entry.value is! Map) continue;
        final values = _percentages(entry.value['lastWatchDuration']);
        if (values.isEmpty) continue;
        final key = _progressKey(catalogKey(id));
        values.addAll(_percentages(box.get(key)));
        changes[key] = values;
      }
    }
    changes[_imported] = true;
    await box.putAll(changes);
  }

  Future<Map<int, double>> percentages(String key) async {
    if (key.startsWith('id:')) await importLegacyProgress();
    final box = await appBox();
    return _percentages(box.get(_progressKey(key)));
  }

  /// All readers share an immutable projection of a Hive snapshot. Writes always
  /// replace the list, so a different box or an update invalidates the snapshot.
  Future<List<WatchHistoryEntry>> recent() async {
    final box = await appBox();
    final List rows = box.get(_key) ?? const [];
    if (identical(rows, _raw)) return _recent;
    final byKey = <String, WatchHistoryEntry>{};
    for (final (index, row) in rows.indexed) {
      final item = WatchHistoryEntry.decode(row, index);
      if (item == null) continue;
      final key = item.key;
      final previous = byKey[key];
      if (previous == null || previous.updatedAt <= item.updatedAt)
        byKey[key] = item;
    }
    final sorted = byKey.values.toList(growable: false)
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _byKey = byKey;
    _recent = UnmodifiableListView(sorted);
    _raw = rows;
    return _recent;
  }

  Future<WatchHistoryEntry?> find(String key) async {
    await recent();
    return _byKey[key];
  }

  Future<void> record(WatchHistoryEntry entry) async {
    if (entry.title.trim().isEmpty) return;
    if (entry.id > 0 && entry.episode != null) await importLegacyProgress();
    final box = await appBox();
    final key = entry.key;
    final List rows = box.get(_key) ?? const [];
    final updated = <dynamic>[];
    Map? previous;
    int? timestamp;
    for (final (index, row) in rows.indexed) {
      if (row is! Map || WatchHistoryEntry.keyOf(row) != key) {
        updated.add(row);
        continue;
      }
      final at = WatchHistoryEntry.decode(row, index)?.updatedAt ?? index;
      if (timestamp == null || at >= timestamp) {
        previous = row;
        timestamp = at;
      }
    }
    final now = DateTime.now().millisecondsSinceEpoch;
    updated.add({
      ...?previous,
      ...entry.toMap(),
      'updatedAt': now,
      if (entry.coverImage.isEmpty && previous?['imageUrl'] != null)
        'imageUrl': previous!['imageUrl'],
      if (entry.episode == null) 'episode': null,
    });
    final changes = <String, dynamic>{_key: updated};
    if (entry.episode case final episode?) {
      final progressKey = _progressKey(key);
      changes[progressKey] = _percentages(box.get(progressKey))
        ..[episode] = (entry.fraction * 100).clamp(0.0, 100.0);
    }
    await box.putAll(changes);
    revision.value++;
  }

  Future<void> remove(WatchHistoryEntry entry) async {
    if (entry.id > 0) await importLegacyProgress();
    final box = await appBox();
    final List rows = box.get(_key) ?? const [];
    final key = entry.key;
    final retained = [
      for (final row in rows)
        if (row is! Map || WatchHistoryEntry.keyOf(row) != key) row,
    ];
    final source = entry.sourceKey;
    await box.putAll({
      _key: retained,
      _progressKey(key): null,
      if (source != null)
        'subIndoWatched': Map.of(box.get('subIndoWatched') ?? const {})
          ..remove(source),
    });
    revision.value++;
    await ResumeSession.clearIf(entry.matchesSession);
  }
}
