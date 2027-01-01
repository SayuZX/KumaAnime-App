import 'package:hive/hive.dart';
import 'package:kumaanime/core/music/catalog.dart';

typedef MusicSession = ({
  int index,
  int duration,
  int position,
  bool shuffle,
  int repeat,
  bool clearedUpcoming,
  List<int> played,
  List<int> remaining,
  List<int> autoQueued,
});

class MusicLibraryStore {
  MusicLibraryStore(this._box);

  final Box _box;

  Object? _read(String key) =>
      _box.get('music.library.$key') ??
      _box.get('music.youtube.$key') ??
      _box.get('music.$key');

  static List<MusicTrack> decodeTracks(
    Object? value, {
    bool playableOnly = false,
  }) {
    if (value is! List) return [];
    return [
      for (final item in value.whereType<Map>())
        if (MusicTrack.fromStorage(item) case final track?)
          if (!playableOnly || track.playable) track,
    ];
  }

  static List<Map> encodeTracks(List<MusicTrack> tracks) =>
      tracks.map((track) => track.toMap()).toList();

  List<MusicTrack> readTracks(String key) =>
      decodeTracks(_read(key), playableOnly: key == 'queue');

  Map<String, List<MusicTrack>> readPlaylists() {
    final saved = _read('playlists');
    if (saved is! Map) return {};
    return {
      for (final entry in saved.entries)
        if (entry.key is String && entry.value is List)
          entry.key as String: decodeTracks(entry.value),
    };
  }

  Map<String, int> readPlayCounts() {
    final saved = _box.get('music.playCounts');
    if (saved is! Map) return {};
    return {
      for (final entry in saved.entries)
        if (entry.value case final num count)
          entry.key.toString(): count.toInt(),
    };
  }

  MusicSession? readSession(List<MusicTrack> queue) {
    final saved = _read('session');
    if (saved is! Map) return null;
    final at = saved['index'];
    if (at is! int || at < 0) return null;
    bool matches(MusicTrack track) =>
        track.provider == saved['provider'] && track.id == saved['id'];
    // Prefer the exact occurrence. Legacy filtering can shift the index.
    final index = at < queue.length && matches(queue[at])
        ? at
        : queue.indexWhere(matches);
    if (index < 0) return null;
    final measured = saved['duration'];
    final duration = measured is int && measured > 0
        ? measured
        : queue[index].seconds * 1000;
    final offset = saved['position'];
    final mode = saved['repeat'];
    List<int> order(String key) {
      final positions = saved[key];
      if (positions is! List || positions.length > queue.length || at != index)
        return [];
      final seen = <int>{};
      for (final n in positions) {
        if (n is! int || n < 0 || n >= queue.length || !seen.add(n)) return [];
      }
      return seen.toList(growable: false);
    }

    return (
      played: order('played'),
      remaining: order('remaining'),
      autoQueued: order('autoQueued'),
      index: index,
      duration: duration,
      position: offset is int ? offset.clamp(0, duration) : 0,
      shuffle: saved['shuffle'] == true,
      repeat: mode is int ? mode.clamp(0, 2) : 0,
      clearedUpcoming: saved['clearedUpcoming'] == true,
    );
  }

  Future<void> clearHistory() => _box.putAll({
    'music.playCounts': const <String, int>{},
    'music.library.history': const <Map>[],
  });

  Future<void> save(String key, Object value) {
    final storageKey = switch (key) {
      'audio' ||
      'session' ||
      'queue' ||
      'playlists' ||
      'favorites' ||
      'history' => 'music.library.$key',
      _ => 'music.$key',
    };
    return _box.put(storageKey, value);
  }
}
