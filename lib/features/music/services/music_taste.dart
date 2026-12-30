import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';

/// Only local choices and bounded lists of IDs are retained. No raw queries,
/// video metadata, playback media or platform statistics are saved here.
class MusicTaste extends ChangeNotifier {
  MusicTaste(this._box) {
    final data = _box.get(_key);
    if (data is! Map) return;
    _useLibrary = data['useLibrary'] != false;
    void loadGenres(String key, Set<MusicGenre> target) {
      final names = data[key];
      if (names is List) {
        target.addAll(MusicGenre.values.where((g) => names.contains(g.name)));
      }
    }

    loadGenres('favorites', _favorites);
    loadGenres('hidden', _hidden);
    _favorites.removeAll(_hidden);
    final dismissed = data['dismissed'];
    if (dismissed is List)
      _dismissed.addAll(dismissed.whereType<String>().take(_limit));
    final searched = data['searched'];
    if (searched is List)
      _searched.addAll(searched.whereType<String>().take(_searchLimit));
    final signals = data['signals'];
    if (signals is Map) {
      for (final entry in signals.entries.take(_limit)) {
        final id = entry.key;
        final value = entry.value;
        if (id is String && value is int) _signals[id] = value.clamp(-3, 3);
      }
    }
  }

  static const _key = 'music.taste';
  static const _limit = 300;
  static const _searchLimit = 30;
  final Box _box;
  final _favorites = <MusicGenre>{};
  final _hidden = <MusicGenre>{};
  final _dismissed = <String>{};
  final _searched = <String>{};
  final _signals = <String, int>{};
  bool _useLibrary = true;
  bool _disposed = false;
  bool _storageFailed = false;
  int _revision = 0;

  int get revision => _revision;
  bool get storageFailed => _storageFailed;
  bool get useLibrary => _useLibrary;
  bool get hasDismissals => _dismissed.isNotEmpty;
  bool isFavorite(MusicGenre genre) => _favorites.contains(genre);
  bool isHidden(MusicGenre genre) => _hidden.contains(genre);
  bool get hasPreferences =>
      _favorites.isNotEmpty || _signals.isNotEmpty || _searched.isNotEmpty;
  int signal(MusicTrack track) => _signals[track.id] ?? 0;

  bool includes(MusicTrack track) =>
      MusicTrendingService.allowed(track) &&
      !_dismissed.contains(track.id) &&
      signal(track) > -2 &&
      (_hidden.isEmpty || !MusicTrendingService.genres(track).any(isHidden));

  int affinity(MusicTrack track) {
    if (track.madeForKids || !track.isYouTube) return 0;
    final genre =
        _favorites.isNotEmpty &&
        MusicTrendingService.genres(track).any(isFavorite);
    return (genre ? 4 : 0) +
        (_useLibrary && _searched.contains(track.id) ? 2 : 0) +
        signal(track) * 3;
  }

  void useLibraryForPicks(bool value) {
    if (_useLibrary == value) return;
    _useLibrary = value;
    if (!value) {
      _signals.clear();
      _searched.clear();
    }
    _save();
  }

  void favoriteGenre(MusicGenre genre, bool selected) {
    if (selected) {
      _hidden.remove(genre);
      _favorites.add(genre);
    } else {
      _favorites.remove(genre);
    }
    _save();
  }

  void hideGenre(MusicGenre genre, bool selected) {
    if (selected) {
      _favorites.remove(genre);
      _hidden.add(genre);
    } else {
      _hidden.remove(genre);
    }
    _save();
  }

  void skip(MusicTrack track) => _listen(track, -1);
  void complete(MusicTrack track) => _listen(track, 1);

  void _listen(MusicTrack track, int change) {
    if (!track.isYouTube || track.madeForKids || !_useLibrary) return;
    final previous = _signals.remove(track.id) ?? 0;
    final next = (previous + change).clamp(-3, 3);
    if (next != 0) _signals[track.id] = next;
    if (_signals.length > _limit) _signals.remove(_signals.keys.first);
    _save();
  }

  void searched(Iterable<MusicTrack> matches) {
    if (!_useLibrary) return;
    var changed = false;
    for (final track in matches.where(includes).take(3)) {
      _searched.remove(track.id);
      _searched.add(track.id);
      if (_searched.length > _searchLimit) _searched.remove(_searched.first);
      changed = true;
    }
    if (changed) _save();
  }

  void notInterested(MusicTrack track) {
    if (!track.isYouTube || track.madeForKids || !_dismissed.add(track.id))
      return;
    if (_dismissed.length > _limit) _dismissed.remove(_dismissed.first);
    _save();
  }

  void clearDismissals() {
    _dismissed.clear();
    _save();
  }

  void clearHistory() {
    _searched.clear();
    _signals.clear();
    _save();
  }

  void reset() {
    _favorites.clear();
    _hidden.clear();
    _dismissed.clear();
    _useLibrary = false;
    clearHistory();
  }

  void _save() {
    _revision++;
    unawaited(_persist(_revision));
    notifyListeners();
  }

  Future<void> _persist(int revision) async {
    var failed = false;
    try {
      await _box.put(_key, {
        'useLibrary': _useLibrary,
        'favorites': _favorites.map((g) => g.name).toList(),
        'hidden': _hidden.map((g) => g.name).toList(),
        'dismissed': _dismissed.toList(),
        'searched': _searched.toList(),
        'signals': Map.of(_signals),
      });
    } on HiveError {
      failed = true;
    } on Exception {
      failed = true;
    }
    if (!_disposed && revision == _revision && failed != _storageFailed) {
      _storageFailed = failed;
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
