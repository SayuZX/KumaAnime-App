import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:hive/hive.dart' show Box;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/data/hive.dart';

final watchlistRevision = ValueNotifier<int>(0);

Future<bool> isLocalBookmarked(int id) async {
  try {
    final box = await appBox();
    final List<dynamic> bookmarks = box.get('bookmarks') ?? [];
    return bookmarks.any((item) => item is Map && item['id'] == id);
  } catch (_) {
    return false;
  }
}

Future<void> toggleLocalBookmark(
  int id,
  String title,
  String imageUrl, {
  int? totalEpisodes,
}) async {
  try {
    final box = await appBox();
    await _storeBookmark(box, id, title, imageUrl, totalEpisodes, toggle: true);
  } catch (err) {
    Logs.app.log(err.toString());
  }
}

Future<bool> addLocalBookmark(
  int id,
  String title,
  String imageUrl, {
  int? totalEpisodes,
}) async {
  final box = await appBox();
  return _storeBookmark(box, id, title, imageUrl, totalEpisodes, toggle: false);
}

Future<bool> _storeBookmark(
  Box box,
  int id,
  String title,
  String imageUrl,
  int? totalEpisodes, {
  required bool toggle,
}) async {
  final List<dynamic> saved = box.get('bookmarks') ?? const [];
  final index = saved.indexWhere((item) => item is Map && item['id'] == id);
  if (index >= 0 && !toggle) return false;
  final bookmarks = List<dynamic>.of(saved);
  if (index >= 0) {
    bookmarks.removeAt(index);
  } else {
    bookmarks.add({
      'id': id,
      'title': title,
      'imageUrl': imageUrl,
      'totalEpisodes': totalEpisodes,
    });
  }
  await box.put('bookmarks', bookmarks);
  watchlistRevision.value++;
  return index < 0;
}
