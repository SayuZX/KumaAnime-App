import 'dart:math';

import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/features/music/services/music_taste.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';

/// A snapshot shared by the recommendation shelves, not the public charts.
class MusicAffinity {
  MusicAffinity({
    required this.taste,
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    required Iterable<List<MusicTrack>> playlists,
    Map<String, int> playCounts = const {},
  }) : _profile = _ListeningProfile(
         taste,
         history,
         favorites,
         playCounts,
         playlists: playlists,
       );

  final MusicTaste taste;
  final _ListeningProfile _profile;

  bool get personalized => _profile.hasEvidence || taste.hasPreferences;
  double artistAffinity(MusicTrack track) => _profile.artistAffinity(track);
  List<double> listeningSample(MusicTrack track) =>
      _profile.features(track, .5);
  int affinity(MusicTrack track) =>
      taste.includes(track) ? _profile.score(track).round() : 0;

  List<MusicTrack> recommend(
    List<MusicTrack> candidates, {
    bool curated = false,
  }) => _profile.rank(candidates, curated: curated);
}

class _ArtistHistory {
  int plays = 0;
  double affinity = 0;
  int outcomes = 0;
  int balance = 0;
  double library = 0;
}

/// History is newest first, with one row per video. A favorite can also be in
/// history and several playlists; count its plays and outcomes only once.
class _ListeningProfile {
  _ListeningProfile(
    this.taste,
    List<MusicTrack> history,
    List<MusicTrack> favorites,
    this.playCounts, {
    Iterable<List<MusicTrack>> playlists = const [],
  }) {
    if (!_enabled) return;
    final known = <String>{};
    var maxPlays = 0;
    void add(MusicTrack track, double lift, {bool played = false}) {
      final artist = _artists.putIfAbsent(
        MusicTrendingService.artistKey(track),
        _ArtistHistory.new,
      );
      final signal = taste?.signal(track) ?? 0;
      if (signal >= 0) artist.library += lift;
      if (!known.add(track.id)) return;
      final plays = max(played ? 1 : 0, playCounts[track.id] ?? 0);
      artist.plays += plays;
      maxPlays = max(maxPlays, artist.plays);
      artist.balance += signal;
      artist.outcomes += signal.abs();
      final weight = signal < 0 ? -1.0 : lift + log(1 + plays) + signal;
      for (final genre in MusicTrendingService.genres(track)) {
        _genres[genre] = (_genres[genre] ?? 0) + weight;
      }
    }

    for (final (i, track) in history.take(100).indexed) {
      if (!includes(track)) continue;
      final recent = 1 / (1 + i / 8);
      _recent[track.id] = recent;
      add(track, recent, played: true);
    }
    for (final (i, track) in favorites.take(100).indexed) {
      if (!includes(track)) continue;
      final liked = 1 + 1 / (1 + i / 12);
      _liked[track.id] = liked;
      add(track, liked);
    }
    for (final track in playlists.expand((list) => list).take(200)) {
      if (includes(track)) add(track, .5);
    }
    _enough = known.length >= 3;
    if (_enough && maxPlays > 0) {
      final scale = log(1 + maxPlays);
      for (final artist in _artists.values) {
        artist.affinity = log(1 + artist.plays) / scale;
      }
    }
  }

  final MusicTaste? taste;
  final Map<String, int> playCounts;
  final _artists = <String, _ArtistHistory>{};
  final _genres = <MusicGenre, double>{};
  final _recent = <String, double>{};
  final _liked = <String, double>{};
  bool _enough = false;

  bool get _enabled => taste?.useLibrary ?? true;
  bool get hasEvidence => _enabled && _enough;
  bool includes(MusicTrack track) =>
      taste?.includes(track) ?? MusicTrendingService.allowed(track);

  double artistAffinity(MusicTrack track) {
    if (!hasEvidence || !includes(track)) return 0;
    return _artists[MusicTrendingService.artistKey(track)]?.affinity ?? 0;
  }

  List<double> features(MusicTrack track, double sourceRank) {
    final artist = _artists[MusicTrendingService.artistKey(track)];
    final balance = artist == null
        ? 0.0
        : artist.balance / (1 + artist.outcomes);
    return [
      1,
      sourceRank,
      artistAffinity(track),
      balance / 2,
      (taste?.signal(track) ?? 0) < 0 ? 1 : 0,
      _liked.containsKey(track.id) ? 1 : 0,
      track.isVideo ? 1 : 0,
      MusicTaste.songKey(track) != MusicTrendingService.songKey(track) ? 1 : 0,
      _recent.containsKey(track.id) ? 0 : 1,
    ];
  }

  double score(MusicTrack track, {DateTime? dialAt}) {
    final feedback = taste?.affinity(track) ?? 0;
    if (!_enabled) return feedback.toDouble();
    final session = taste?.sessionAffinity(track) ?? 0.0;
    // Starts count as plays, even for early skips. Do not promote a skipped
    // recording just because the listener has started it many times.
    if ((taste?.signal(track) ?? 0) < 0) return session - 5;
    // Older libraries have counts and recency order but no listening times.
    final weight = dialAt == null ? null : taste?.dialWeight(track, dialAt);
    final plays = weight?.plays ?? max(0, playCounts[track.id] ?? 0).toDouble();
    final recent = weight?.recency ?? _recent[track.id] ?? 0.0;
    final liked = _liked[track.id] ?? 0.0;
    var result = session + feedback + liked * 1.5;
    result += dialAt != null
        ? 2 * (log(1 + plays) + recent)
        : .5 * log(1 + plays) - recent;
    if (!hasEvidence) return result;
    final artist = _artists[MusicTrendingService.artistKey(track)];
    if (artist != null) {
      result +=
          2 * artist.affinity +
          log(1 + artist.library) * .65 +
          2 * artist.balance / (1 + artist.outcomes);
    }
    var genreWeight = 0.0;
    for (final genre in MusicTrendingService.genres(track)) {
      genreWeight = max(genreWeight, _genres[genre] ?? 0.0);
    }
    return result + genreWeight / (1 + genreWeight);
  }

  List<MusicTrack> rank(
    Iterable<MusicTrack> candidates, {
    bool curated = false,
    DateTime? dialAt,
    List<MusicTrack> queue = const [],
    MusicTrack? current,
    int? limit,
  }) {
    final ids = <String>{};
    final songs = <String>{};
    void exclude(MusicTrack track) {
      ids.add(track.id);
      songs.add(MusicTaste.songKey(track));
    }

    if (current != null) exclude(current);
    queue.forEach(exclude);
    final ranked = <({MusicTrack track, int index, double score})>[];
    final now = dialAt ?? DateTime.now();
    final dial = dialAt != null;
    final count = candidates.length;
    final model = taste;
    for (final (index, track) in candidates.indexed) {
      if (!includes(track) ||
          ids.contains(track.id) ||
          songs.contains(MusicTaste.songKey(track)))
        continue;
      if (dial &&
          model != null &&
          ((model.shortStart(track) && !_liked.containsKey(track.id)) ||
              (model.signal(track) < 0 &&
                  model.dialWeight(track, now) == null))) {
        continue;
      }
      var points = score(track, dialAt: dialAt);
      if (!dial) {
        // Sort by log odds: sigmoid is monotone and is only needed for learning.
        final sourceRank = 1 - index / count;
        if (model != null && model.useLibrary) {
          points = points * .65 + model.score(features(track, sourceRank));
        } else {
          points += 1.6 * sourceRank;
        }
        if (!curated) {
          if (track.official) points += .6;
          if (MusicTrendingService.publishedWithin(track, now, 30))
            points += .3;
        }
      }
      if (track.isVideo && (dial || model?.useLibrary != true)) points -= 1.25;
      ranked.add((track: track, index: index, score: points));
    }
    ranked.sort((a, b) {
      final order = b.score.compareTo(a.score);
      return order != 0 ? order : a.index.compareTo(b.index);
    });

    final counts = <String, int>{};
    final pending = <({MusicTrack track, String artist})>[];
    const rules = MusicTrendingRules();
    for (final item in ranked) {
      final track = item.track;
      if (!ids.add(track.id) || !songs.add(MusicTaste.songKey(track))) continue;
      final artist = MusicTrendingService.artistKey(track);
      final count = counts[artist] ?? 0;
      if (!dial && count >= rules.maxPerArtist) continue;
      counts[artist] = count + 1;
      pending.add((track: track, artist: artist));
    }

    if (current != null &&
        model != null &&
        model.useLibrary &&
        pending.length > 3) {
      final fresh = pending.where((p) => !model.recentlyPlayed(p.track, now));
      if (fresh.take(3).length == 3) {
        pending.removeWhere((p) => model.recentlyPlayed(p.track, now));
      }
    }

    // Seed spacing with the actual queue tail. Relax the gap only if no
    // alternative remains, choosing the least recently heard artist first.
    const gap = MusicRecommendationEngine.artistGap;
    final last = <String, int>{};
    if (queue.isEmpty && current != null) {
      last[MusicTrendingService.artistKey(current)] = -1;
    }
    for (var i = max(0, queue.length - gap + 1); i < queue.length; i++) {
      last[MusicTrendingService.artistKey(queue[i])] = i - queue.length;
    }
    final result = <MusicTrack>[];
    while (pending.isNotEmpty && (limit == null || result.length < limit)) {
      var best = 0;
      var longest = 0;
      for (var i = 0; i < pending.length; i++) {
        final distance = result.length - (last[pending[i].artist] ?? -gap);
        if (distance > longest) {
          best = i;
          longest = distance;
        }
        if (distance >= gap) break;
      }
      final next = pending.removeAt(best);
      last[next.artist] = result.length;
      result.add(next.track);
    }
    return result;
  }
}

class MusicRecommendationEngine {
  MusicRecommendationEngine._();

  static const int artistGap = 3;

  /// Builds Speed Dial (up to 9 most-loved/recent tracks for quick 3x3 launch).
  static List<MusicTrack> buildSpeedDial({
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    required Map<String, int> playCounts,
    List<MusicTrack> fallbackTrending = const [],
    MusicTaste? taste,
    DateTime? now,
  }) {
    final profile = _ListeningProfile(taste, history, favorites, playCounts);
    final at = now ?? DateTime.now();
    final result = profile._enabled
        ? profile.rank(history.followedBy(favorites), dialAt: at, limit: 9)
        : <MusicTrack>[];
    if (result.length < 9 && fallbackTrending.isNotEmpty) {
      result.addAll(
        profile.rank(
          fallbackTrending,
          dialAt: at,
          queue: result,
          limit: 9 - result.length,
        ),
      );
    }
    return result;
  }

  /// Extracts top affinity artists from user history + favorites for personalized
  /// recommendations & Daily Mix queries.
  static List<String> topAffinityArtists({
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    int limit = 4,
    Map<String, int> playCounts = const {},
  }) {
    final counts = <String, double>{};
    final labels = <String, String>{};
    void add(MusicTrack track, double points) {
      final name = track.artist.trim();
      if (name.isEmpty) return;
      final key = MusicTrendingService.artistKey(track);
      labels[key] ??= name;
      counts[key] = (counts[key] ?? 0) + points;
    }

    for (var i = 0; i < history.length; i++) {
      add(
        history[i],
        max(0.5, 4.0 - i * 0.1) +
            log(1 + max(0, playCounts[history[i].id] ?? 0)),
      );
    }
    for (final track in favorites) {
      add(track, 3.0);
    }
    final artists = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return [for (final key in artists.take(limit)) labels[key]!];
  }

  /// Merge channel recommendations already fetched for the current session.
  /// A repeated row in one batch is not an independent vote.
  static List<MusicTrack> blendRadio(
    List<List<MusicTrack>> batches,
    List<MusicTrack> queue,
  ) {
    if (batches.length <= 1) return batches.firstOrNull ?? const [];
    final familiar = queue.map(MusicTrendingService.artistKey).toSet();
    final votes =
        <String, ({MusicTrack track, int index, int count, double score})>{};
    for (final (i, batch) in batches.take(3).indexed) {
      final seen = <String>{};
      final unique = batch.where((t) => seen.add(t.id)).toList();
      for (final (rank, song) in unique.indexed) {
        final prev = votes[song.id];
        final prior = familiar.contains(MusicTrendingService.artistKey(song))
            ? .15
            : 0.0;
        final count = prev?.count ?? 0;
        votes[song.id] = (
          track: prev?.track ?? song,
          index: prev?.index ?? votes.length,
          count: count + 1,
          score:
              (prev?.score ?? prior) +
              (i == 0 ? 1.0 : .6) * (1 - rank / unique.length) +
              .25 * count,
        );
      }
    }
    final ranked = votes.values.toList()
      ..sort((a, b) {
        final order = b.score.compareTo(a.score);
        return order == 0 ? a.index.compareTo(b.index) : order;
      });
    return [for (final pick in ranked) pick.track];
  }

  static List<MusicTrack> queueRecommendations({
    required MusicTrack current,
    required List<MusicTrack> queue,
    required List<MusicTrack> related,
    MusicTaste? taste,
    List<MusicTrack> history = const [],
    List<MusicTrack> favorites = const [],
    Map<String, int> playCounts = const {},
  }) {
    if (related.isEmpty || !current.isYouTube || current.madeForKids) {
      return const [];
    }
    return _ListeningProfile(
      taste,
      history,
      favorites,
      playCounts,
    ).rank(related, current: current, queue: queue);
  }

  /// OpenTune-style smart shuffle & autoplay candidate ranker enforcing
  /// `artistGap = 3` so consecutive songs don't bunch up on the same artist.
  static List<MusicTrack> spreadByArtist(
    List<MusicTrack> input, {
    Set<String> excludeIds = const {},
    int? seed,
  }) {
    final seen = <(String, String)>{};
    return _spread([
      for (final t in input)
        if (!excludeIds.contains(t.id) && seen.add((t.provider, t.id))) t,
    ], seed: seed);
  }

  static List<MusicTrack> _spread(List<MusicTrack> pool, {int? seed}) {
    if (pool.length < 2) return pool;
    pool.shuffle(Random(seed));
    final byArtist = <String, List<MusicTrack>>{};
    for (final track in pool) {
      final key = MusicTrendingService.artistKey(track);
      (byArtist[key] ??= []).add(track);
    }
    final ordered = <MusicTrack>[];
    final recent = <String>[];
    String? album;
    while (byArtist.isNotEmpty) {
      // Give the largest remaining group the first available slot, so a
      // prolific artist doesn't monopolize the tail. Relax spacing in stages.
      var bestGap = -1;
      var bestCount = 0;
      late String picked;
      var pickIndex = 0;
      for (final entry in byArtist.entries) {
        final songs = entry.value;
        final last = recent.lastIndexOf(entry.key);
        final gap = last < 0 ? artistGap : recent.length - last;
        var index = songs.length - 1;
        if (album != null && songs[index].albumId == album) {
          final other = songs.lastIndexWhere((song) => song.albumId != album);
          if (other >= 0) index = other;
        }
        final differentAlbum = album == null || songs[index].albumId != album;
        final priority = gap * 2 + (differentAlbum ? 1 : 0);
        if (priority > bestGap ||
            (priority == bestGap && songs.length > bestCount)) {
          bestGap = priority;
          bestCount = songs.length;
          picked = entry.key;
          pickIndex = index;
        }
      }
      final group = byArtist[picked]!;
      final track = group.removeAt(pickIndex);
      if (group.isEmpty) byArtist.remove(picked);
      ordered.add(track);
      album = track.albumId;
      recent.add(picked);
      if (recent.length >= artistGap) recent.removeAt(0);
    }
    return ordered;
  }
}
