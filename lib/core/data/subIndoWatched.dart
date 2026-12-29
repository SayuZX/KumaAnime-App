import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/data/watch_history.dart';

class SubIndoWatched {
  static const _animeOrigins = {'id', 'en', 'id_animeindo', 'id_samehadaku'};
  static bool isAnime(String contentId) {
    final separator = contentId.indexOf(':');
    return separator > 0 &&
        _animeOrigins.contains(contentId.substring(0, separator));
  }

  static const String _key = 'subIndoWatched';

  static Set<int> _parseList(dynamic raw) {
    if (raw is! List) return {};
    return raw
        .map((e) => e is int ? e : int.tryParse(e.toString()) ?? 0)
        .toSet();
  }

  static Future<(Set<int>, int?)> progress(String animeId) async {
    final box = await appBox();
    final entry = box.get(_key)?[animeId];
    if (entry is! Map) return (<int>{}, null);
    final last = entry['last'];
    return (
      _parseList(entry['watched']),
      last is int ? last : int.tryParse('$last'),
    );
  }

  static Future<void> mark(String animeId, int episodeNumber) async {
    final box = await appBox();
    final all = Map.from(box.get(_key) ?? {});
    final entry = Map.from(all[animeId] ?? {});
    final watched = _parseList(entry['watched'])..add(episodeNumber);
    entry['watched'] = watched.toList()..sort();
    entry['last'] = episodeNumber;
    all[animeId] = entry;
    await box.put(_key, all);
  }

  static Future<void> markAll(String animeId, List<int> episodeNumbers) async {
    if (episodeNumbers.isEmpty) return;
    final box = await appBox();
    final all = Map.from(box.get(_key) ?? {});
    final entry = Map.from(all[animeId] ?? {});
    entry['watched'] = (episodeNumbers.toSet().toList()..sort());
    entry['last'] = episodeNumbers.reduce((a, b) => a > b ? a : b);
    all[animeId] = entry;
    await box.put(_key, all);
  }

  static Future<void> reset(String animeId) async {
    final history = WatchHistory.instance;
    final entry = await history.find(WatchHistory.sourceKey(animeId));
    if (entry != null) return history.remove(entry);
    final box = await appBox();
    final all = Map.from(box.get(_key) ?? {});
    all.remove(animeId);
    await box.put(_key, all);
  }
}
