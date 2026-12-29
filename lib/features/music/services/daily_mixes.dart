import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';

/// Mixes are snapshots. Opening one never resolves a synthetic YouTube ID.
abstract final class DailyMixes {
  static List<MusicAlbum> build({
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    required Map<String, int> playCounts,
    required DateTime day,
    required bool indonesian,
  }) {
    final seen = <(String, String)>{};
    final songs = [
      for (final track in history.followedBy(favorites))
        if (seen.add((track.provider, track.id))) track,
    ];
    if (songs.length < 6) return const [];
    final seed = day.year * 10000 + day.month * 100 + day.day;
    final mixes = <MusicAlbum>[];
    void add(String id, String title, List<MusicTrack> tracks) {
      if (tracks.length < 6) return;
      final selection = tracks.take(30).toList(growable: false);
      final artists = selection.map((t) => t.artist).toSet().take(3).join(', ');
      mixes.add(
        MusicAlbum(
          id: 'mix:$id',
          title: title,
          artist: artists,
          isPlaylist: true,
          tracks: selection,
        ),
      );
    }

    final personal = MusicRecommendationEngine.spreadByArtist(
      songs,
      seed: seed,
    );
    add('day', indonesian ? 'Mix harian' : 'Daily mix', personal);
    final replay = history.where((t) => (playCounts[t.id] ?? 0) > 1).toList()
      ..sort((a, b) => playCounts[b.id]!.compareTo(playCounts[a.id]!));
    add('repeat', indonesian ? 'Sering diputar' : 'On repeat', replay);
    final artists = MusicRecommendationEngine.topAffinityArtists(
      history: history,
      favorites: favorites,
      limit: 3,
    );
    for (final artist in artists) {
      final name = artist.trim().toLowerCase();
      final own = <MusicTrack>[];
      final other = <MusicTrack>[];
      for (final song in personal) {
        (song.artist.trim().toLowerCase() == name ? own : other).add(song);
      }
      if (own.length < 3 || other.length < 3) continue;
      final around = <MusicTrack>[];
      for (var i = 0; i < own.length && around.length < 30; i++) {
        around.add(own[i]);
        if (i < other.length) around.add(other[i]);
      }
      add(name, '$artist Mix', around);
    }
    return mixes;
  }
}
