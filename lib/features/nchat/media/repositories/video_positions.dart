import 'dart:io';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/features/nchat/settings/storage/cache.dart'
    show cacheDigest;

/// Only opaque, account-scoped IDs. No paths, URLs, or one-time previews.
final class VideoPositions {
  VideoPositions(String owner)
    : _key = 'nchat_video_positions:${cacheDigest(owner)}';

  static const capacity = 96;
  final String _key;
  Box<dynamic>? get _box {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  static Duration resumable(Duration position, Duration duration) =>
      position >= const Duration(seconds: 1) &&
          duration - position > const Duration(seconds: 1)
      ? position
      : Duration.zero;

  Duration read(String id, Duration duration) {
    final rows = _box?.get(_key);
    final value = rows is Map ? rows[id] : null;
    return value is int
        ? resumable(Duration(milliseconds: value), duration)
        : Duration.zero;
  }

  Future<void> save(String id, Duration position, Duration duration) async {
    final box = _box;
    if (box == null || duration <= Duration.zero) return;
    final old = box.get(_key);
    final next = resumable(position, duration).inMilliseconds;
    if (next == 0 && (old is! Map || !old.containsKey(id))) return;
    final rows = <String, int>{
      if (old is Map)
        for (final entry in old.entries)
          if (entry.key is String && entry.value is int && entry.key != id)
            entry.key as String: entry.value as int,
      if (next > 0) id: next,
    };
    while (rows.length > capacity) {
      rows.remove(rows.keys.first);
    }
    try {
      await box.put(_key, rows);
    } on HiveError {
      // Sign-out may close the box while the viewer is exiting.
    } on FileSystemException {
      // A full disk must not hold the player or the audio session open.
    }
  }
}
