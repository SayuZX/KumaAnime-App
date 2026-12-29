import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/database.dart';

const _animeInfoLruCapacity = 40;
final _key = HiveKey.animeSpecificPreference.name;

Future<AnimeSpecificPreference?> getAnimeSpecificPreference(
  String anilistId,
) async {
  if (currentUserSettings?.database != Databases.anilist) return null;
  final box = await appBox(HiveBox.animeInfo);
  final Map? saved = box.get(_key);
  final Map? item = saved?[anilistId];
  if (item == null || item.isEmpty) return AnimeSpecificPreference();

  final preference = AnimeSpecificPreference.fromMap(
    item.cast<String, dynamic>(),
  );
  final entries = Map.of(saved!);
  entries[anilistId] = {
    ...item,
    'lastAccessed': DateTime.now().millisecondsSinceEpoch,
  };
  await box.put(_key, entries);
  return preference;
}

Future<void> saveAnimeSpecificPreference(
  String anilistId,
  AnimeSpecificPreference preference,
) async {
  try {
    await WatchHistory.instance.importLegacyProgress();
    final box = await appBox(HiveBox.animeInfo);
    // Hive exposes pending writes synchronously. Do not yield between get and put.
    final entries = Map<dynamic, dynamic>.of(box.get(_key) ?? const {});
    final item = Map<dynamic, dynamic>.of(entries[anilistId] ?? const {});
    final changes = preference.toMap()
      ..removeWhere((_, value) => value == null);
    entries[anilistId] = item
      ..addAll(changes)
      ..['lastAccessed'] = DateTime.now().millisecondsSinceEpoch;
    if (entries.length > _animeInfoLruCapacity) {
      num lastAccess(Object? value) => switch (value) {
        {'lastAccessed': num time} => time,
        _ => 0,
      };
      // Prefer the current write if multiple updates share a millisecond.
      final oldest = entries.keys.where((key) => key != anilistId).toList()
        ..sort(
          (a, b) => lastAccess(entries[a]).compareTo(lastAccess(entries[b])),
        );
      final excess = entries.length - _animeInfoLruCapacity;
      for (final key in oldest.take(excess)) {
        entries.remove(key);
      }
    }
    await box.put(_key, entries);
  } on Exception catch (error) {
    Logs.app.log('Anime preference write failed: $error');
  }
}
