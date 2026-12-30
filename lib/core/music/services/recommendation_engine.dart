import 'dart:math';

import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/features/music/services/music_taste.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';

/// A single bounded pass over the local library supplies artist preferences
/// for the whole feed. Listening events never update the public feed order.
class MusicAffinity {
  MusicAffinity({
    required this.taste,
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    required Iterable<List<MusicTrack>> playlists,
  }) {
    if (!taste.useLibrary) return;
    void add(MusicTrack track, int weight) {
      if (!taste.includes(track)) return;
      final key = MusicTrendingService.artistKey(track);
      _artists[key] = ((_artists[key] ?? 0) + weight + taste.signal(track))
          .clamp(-3, 6);
      _known.add(track.id);
    }

    for (final (index, track) in history.take(50).indexed) {
      add(track, index < 10 ? 2 : 1);
    }
    for (final track in favorites.take(100)) {
      add(track, 3);
    }
    for (final track in playlists.expand((list) => list).take(200)) {
      add(track, 1);
    }
  }

  final MusicTaste taste;
  final _artists = <String, int>{};
  final _known = <String>{};

  bool get personalized => _known.length >= 3 || taste.hasPreferences;
  int affinity(MusicTrack track) =>
      taste.affinity(track) +
      (personalized ? _artists[MusicTrendingService.artistKey(track)] ?? 0 : 0);

  List<MusicTrack> recommend(
    List<MusicTrack> candidates, {
    bool curated = false,
  }) => MusicTrendingService.curate(
    candidates,
    include: taste.includes,
    affinity: personalized ? affinity : null,
    alreadyCurated: curated,
  );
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
  }) {
    final ranked =
        <(String, String), ({MusicTrack track, int order, double score})>{};
    void score(MusicTrack track, double points) {
      if (!(taste?.includes(track) ?? MusicTrendingService.allowed(track)))
        return;
      final key = (track.provider, track.id);
      final previous = ranked[key];
      final base =
          previous?.score ??
          min((playCounts[track.id] ?? 0) * 4.0, 32.0) +
              (taste?.affinity(track) ?? 0);
      ranked[key] = (
        track: previous?.track ?? track,
        order: previous?.order ?? ranked.length,
        score: base + points,
      );
    }

    for (var i = 0; i < history.length; i++) {
      score(history[i], max(0.0, 20.0 - i * 0.6));
    }
    for (final track in favorites) {
      score(track, 18.0);
    }
    final candidates = ranked.values.toList(growable: false)
      ..sort((a, b) {
        final comparison = b.score.compareTo(a.score);
        return comparison != 0 ? comparison : a.order.compareTo(b.order);
      });
    final result = [for (final entry in candidates.take(9)) entry.track];
    if (result.length == 9 || fallbackTrending.isEmpty) return result;
    final seen = ranked.keys.toSet();
    for (final track in fallbackTrending) {
      if (!(taste?.includes(track) ?? MusicTrendingService.allowed(track)) ||
          !seen.add((track.provider, track.id)))
        continue;
      result.add(track);
      if (result.length == 9) return result;
    }
    return result;
  }

  /// Extracts top affinity artists from user history + favorites for personalized
  /// recommendations & Daily Mix queries.
  static List<String> topAffinityArtists({
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    int limit = 4,
  }) {
    final counts = <String, double>{};
    final labels = <String, String>{};
    void add(MusicTrack track, double points) {
      final name = track.artist.trim();
      if (name.isEmpty) return;
      final key = name.toLowerCase();
      labels[key] ??= name;
      counts[key] = (counts[key] ?? 0) + points;
    }

    for (var i = 0; i < history.length; i++) {
      add(history[i], max(0.5, 4.0 - i * 0.1));
    }
    for (final track in favorites) {
      add(track, 3.0);
    }
    final artists = counts.keys.toList()
      ..sort((a, b) => counts[b]!.compareTo(counts[a]!));
    return [for (final key in artists.take(limit)) labels[key]!];
  }

  static List<MusicTrack> queueRecommendations({
    required MusicTrack current,
    required List<MusicTrack> queue,
    required List<MusicTrack> related,
    MusicTaste? taste,
  }) {
    if (related.isEmpty || !current.isYouTube) return const [];
    final seen = {current.id, for (final track in queue) track.id};
    return MusicTrendingService.curate(
      related,
      include: (track) =>
          !seen.contains(track.id) && (taste?.includes(track) ?? true),
      affinity: taste?.affinity,
    );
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
      final key = track.artist.trim().toLowerCase();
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
