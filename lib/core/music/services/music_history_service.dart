import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/repositories/music_library_store.dart';

/// One set of saved identities shared by the player, discovery and library.
final class MusicHistoryService {
  MusicHistoryService(MusicLibraryStore library, this._save)
    : _library = library,
      favorites = library.readTracks('favorites'),
      history = library.readTracks('history'),
      playCounts = library.readPlayCounts();

  final void Function(String, Object) _save;
  final MusicLibraryStore _library;
  List<MusicTrack>? _duringClear;
  final List<MusicTrack> favorites;
  final List<MusicTrack> history;
  final Map<String, int> playCounts;
  int revision = 0;

  static bool same(MusicTrack a, MusicTrack b) =>
      a.provider == b.provider && a.id == b.id;

  bool liked(MusicTrack track) => favorites.any((item) => same(item, track));

  void favorite(MusicTrack track) {
    if (liked(track)) {
      favorites.removeWhere((item) => same(item, track));
    } else {
      favorites.insert(0, track.addedNow());
    }
    revision++;
    _save('favorites', MusicLibraryStore.encodeTracks(favorites));
  }

  void record(MusicTrack track) {
    final pending = _duringClear;
    if (pending != null) {
      pending.add(track);
      return;
    }
    history.removeWhere((item) => same(item, track));
    history.insert(0, track);
    if (history.length > 100) {
      // An unresolved legacy item must stay available for manual repair.
      var playable = 0;
      history.removeWhere((item) => item.isYouTube && ++playable > 100);
    }
    playCounts[track.id] = (playCounts[track.id] ?? 0) + 1;
    _saveHistory();
  }

  Future<void> clear() async {
    // Replay only new confirmations after the atomic erase. A failed erase
    // leaves the old collection intact and still records concurrent plays.
    final pending = _duringClear = <MusicTrack>[];
    try {
      await _library.clearHistory();
      history.clear();
      playCounts.clear();
      revision++;
    } finally {
      _duringClear = null;
      for (final track in pending) {
        record(track);
      }
    }
  }

  void replaceUnavailable(MusicTrack old, MusicTrack replacement) {
    bool replace(List<MusicTrack> items) {
      if (!items.any((item) => same(item, old))) return false;
      var seen = false;
      items.removeWhere((item) {
        if (!same(item, old) && !same(item, replacement)) return false;
        if (seen) return true;
        seen = true;
        return false;
      });
      final index = items.indexWhere((item) => same(item, old));
      if (index >= 0)
        items[index] = replacement.withAddedAt(items[index].addedAt);
      return true;
    }

    if (replace(favorites)) {
      revision++;
      _save('favorites', MusicLibraryStore.encodeTracks(favorites));
    }
    final count = playCounts.remove(old.id);
    if (count != null) {
      playCounts[replacement.id] = (playCounts[replacement.id] ?? 0) + count;
    }
    if (replace(history) || count != null) _saveHistory();
  }

  bool refreshMetadata(bool Function(List<MusicTrack>) refresh) {
    final liked = refresh(favorites);
    final played = refresh(history);
    if (liked) _save('favorites', MusicLibraryStore.encodeTracks(favorites));
    if (played && _duringClear == null)
      _save('history', MusicLibraryStore.encodeTracks(history));
    if (liked || played) revision++;
    return liked || played;
  }

  void _saveHistory() {
    revision++;
    if (_duringClear != null) return;
    _save('history', MusicLibraryStore.encodeTracks(history));
    _save('playCounts', Map<String, int>.of(playCounts));
  }
}
