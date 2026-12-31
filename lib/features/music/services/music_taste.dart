import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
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
    final songs = data['dismissedSongs'];
    if (songs is Map) {
      for (final entry in songs.entries.take(_limit)) {
        final key = entry.key;
        final id = entry.value;
        if (key is String && id is String && _dismissed.contains(id)) {
          _dismissedSongs[key] = id;
        }
      }
    }
    if (!_useLibrary) return;
    final weights = data['rankWeights'];
    if (weights is List &&
        weights.length == _initial.length &&
        weights.every((w) => w is num && w.isFinite && w.abs() <= 10)) {
      _weights = weights
          .cast<num>()
          .map((n) => n.toDouble())
          .toList(growable: false);
    }
    final listens = data['listens'];
    if (listens is Map) {
      for (final entry in listens.entries.take(_limit)) {
        final id = entry.key;
        if (id is! String) continue;
        if (entry.value case [int at, num plays]
            when at >= 0 && plays.isFinite && plays >= 0) {
          _listens[id] = (at: at, plays: plays.toDouble());
        }
      }
    }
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
  // Intercept, radio prior, log artist plays, completion, skip, like,
  // video, non-original version and novelty. No audio fingerprinting.
  static const _initial = [.2, 1.6, .9, 1.2, -2.2, 1.0, -.5, -.6, .3];
  List<double> _weights = List.of(_initial, growable: false);
  static const _searchLimit = 30;
  static final _version = RegExp(
    r'(?: (?:official |original )?(?:live|acoustic|instrumental|cover|remix|slowed(?: reverb)?|sped up|nightcore|remastered(?: \d{4})?)(?: version| edit)?)+$',
  );
  static final _songs = Expando<String>();
  static final _fingerprints = Expando<String>();

  static String songKey(MusicTrack track) =>
      _songs[track] ??= MusicTrendingService.songKey(track)
          .replaceFirst(_version, '');

  // Keep dismissal matching across uploads without saving title or artist text.
  static String _fingerprint(MusicTrack track) => _fingerprints[track] ??=
      sha256.convert(utf8.encode(songKey(track))).toString();

  final Box _box;
  final _favorites = <MusicGenre>{};
  final _hidden = <MusicGenre>{};
  final _dismissed = <String>{};
  final _dismissedSongs = <String, String>{};
  final _searched = <String>{};
  final _signals = <String, int>{};
  final _listens = <String, ({int at, double plays})>{};
  final _session = <({String artist, String song, int change})>[];
  final _idle = Stopwatch();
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
  int signal(MusicTrack track) =>
      _useLibrary && track.isYouTube && !track.madeForKids
      ? _signals[track.id] ?? 0
      : 0;

  // Session context stays in memory. A finished track favors other songs by
  // the artist, but replaying the very same song immediately is less useful.
  bool get _expired => _idle.elapsed >= const Duration(minutes: 30);

  double sessionAffinity(MusicTrack track) {
    if (!_useLibrary ||
        _session.isEmpty ||
        _expired ||
        !track.isYouTube ||
        track.madeForKids) {
      return 0;
    }
    final artist = MusicTrendingService.artistKey(track);
    final song = songKey(track);
    var weight = 1.0;
    var score = 0.0;
    for (final event in _session.reversed) {
      if (event.artist == artist) {
        score += weight * (event.change < 0 ? -2.5 : 1.25);
        if (event.song == song) score -= weight * 2;
      }
      weight *= .8;
    }
    return score.clamp(-4.0, 2.0);
  }

  bool includes(MusicTrack track) =>
      MusicTrendingService.allowed(track) &&
      !_dismissed.contains(track.id) &&
      (_dismissedSongs.isEmpty ||
          !_dismissedSongs.containsKey(_fingerprint(track))) &&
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
    if (!value) return clearHistory();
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

  // An explicit zero distinguishes a short start from an older library that
  // predates qualified plays. Stopping or closing Nova is not a dislike.
  void started(MusicTrack track) {
    if (!_useLibrary ||
        !MusicTrendingService.allowed(track) ||
        _listens.containsKey(track.id))
      return;
    _listens[track.id] = (at: 0, plays: 0);
    if (_listens.length > _limit) _listens.remove(_listens.keys.first);
    _save();
  }

  bool shortStart(MusicTrack track) =>
      _useLibrary && _listens[track.id]?.plays == 0;

  // The controller reports one event after ten seconds actually heard. Fold
  // older plays into a single decaying total instead of storing an event log.
  void listened(MusicTrack track, {DateTime? at}) {
    if (!_useLibrary || !MusicTrendingService.allowed(track)) return;
    final now = at ?? DateTime.now();
    final previous = dialWeight(track, now)?.plays ?? 0.0;
    _listens.remove(track.id);
    _listens[track.id] = (at: now.millisecondsSinceEpoch, plays: previous + 1);
    if (_listens.length > _limit) _listens.remove(_listens.keys.first);
    _save();
  }

  ({double plays, double recency})? dialWeight(MusicTrack track, DateTime now) {
    if (!_useLibrary || !track.isYouTube || track.madeForKids) return null;
    final tally = _listens[track.id];
    if (tally == null || tally.plays == 0) return null;
    final age = max(0, now.millisecondsSinceEpoch - tally.at);
    final recency = exp(-ln2 * age / (21 * Duration.millisecondsPerDay));
    return (plays: tally.plays * recency, recency: recency);
  }

  bool recentlyPlayed(MusicTrack track, DateTime now) {
    final last = _listens[track.id];
    return _useLibrary &&
        last != null &&
        last.plays > 0 &&
        now.millisecondsSinceEpoch - last.at <
            const Duration(hours: 3).inMilliseconds;
  }

  double score(List<double> features) {
    final weights = _useLibrary ? _weights : _initial;
    var sum = 0.0;
    for (var i = 0; i < weights.length; i++) {
      sum += weights[i] * features[i];
    }
    return sum;
  }

  void skip(MusicTrack track, {List<double>? sample}) =>
      _listen(track, -1, sample);
  void complete(MusicTrack track, {List<double>? sample}) =>
      _listen(track, 1, sample);

  void _listen(MusicTrack track, int change, List<double>? sample) {
    if (!_useLibrary || !MusicTrendingService.allowed(track)) return;
    if (sample != null) {
      final probability = 1 / (1 + exp(-score(sample)));
      final error = (change > 0 ? 1 : 0) - probability;
      for (var i = 0; i < _weights.length; i++) {
        final old = _weights[i];
        _weights[i] = (old + .05 * (error * sample[i] - .001 * old)).clamp(
          -10.0,
          10.0,
        );
      }
    }
    if (_expired) _session.clear();
    _idle
      ..reset()
      ..start();
    _session.add((
      artist: MusicTrendingService.artistKey(track),
      song: songKey(track),
      change: change,
    ));
    if (_session.length > 12) _session.removeAt(0);
    // A change of mind starts a new streak. Even a much-played song can
    // become tiring, and an intentional full replay can redeem a skip.
    final previous = _signals.remove(track.id) ?? 0;
    _signals[track.id] = previous.sign == change
        ? (previous + change).clamp(-3, 3)
        : change;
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
    _dismissedSongs[_fingerprint(track)] = track.id;
    if (_dismissed.length > _limit) {
      final oldest = _dismissed.first;
      _dismissed.remove(oldest);
      _dismissedSongs.removeWhere((_, id) => id == oldest);
    }
    _save();
  }

  void clearDismissals() {
    _dismissed.clear();
    _dismissedSongs.clear();
    _save();
  }

  void clearHistory() {
    _weights.setAll(0, _initial);
    _searched.clear();
    _signals.clear();
    _listens.clear();
    _session.clear();
    _idle
      ..stop()
      ..reset();
    _save();
  }

  void reset() {
    _favorites.clear();
    _hidden.clear();
    _dismissed.clear();
    _dismissedSongs.clear();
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
        'dismissedSongs': Map.of(_dismissedSongs),
        'searched': _searched.toList(),
        'signals': Map.of(_signals),
        if (_useLibrary) 'rankWeights': List<double>.of(_weights),
        'listens': {
          for (final e in _listens.entries) e.key: [e.value.at, e.value.plays],
        },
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
