import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/services/recommendation_engine.dart';
import 'package:kumaanime/features/music/services/music_taste.dart';
import 'package:kumaanime/features/music/services/music_trending.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

/// Mixes are local snapshots. Opening one never resolves a synthetic YouTube ID.
abstract final class DailyMixes {
  static MusicAlbum _mix(String id, String title, List<MusicTrack> tracks) =>
      MusicAlbum(
        id: 'mix:$id',
        title: title,
        artist: tracks.map((track) => track.artist).toSet().take(3).join(', '),
        isPlaylist: true,
        tracks: tracks,
      );

  static List<MusicTrack> _unique(Iterable<MusicTrack> tracks) {
    final seen = <String>{};
    return [
      for (final track in tracks)
        if (track.isYouTube && seen.add(track.id)) track,
    ];
  }

  static List<MusicAlbum> build({
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    required Map<String, int> playCounts,
    required DateTime day,
    required bool indonesian,
    MusicTaste? taste,
    Iterable<MusicTrack> suggestions = const [],
  }) {
    if (taste != null && !taste.useLibrary) return const [];
    final allowed = taste?.includes ?? MusicTrendingService.allowed;
    final songs = _unique(
      history.followedBy(favorites).followedBy(suggestions).where(allowed),
    );
    if (songs.length < 6) return const [];
    final seed = day.year * 10000 + day.month * 100 + day.day;
    final personal = MusicRecommendationEngine.spreadByArtist(
      songs.take(90).toList(),
      seed: seed,
    );
    final replay = _unique(
      history.where((t) => allowed(t) && (playCounts[t.id] ?? 0) > 1),
    )..sort((a, b) => playCounts[b.id]!.compareTo(playCounts[a.id]!));
    return [
      _mix(
        'day',
        indonesian ? 'Mix harian' : 'Daily mix',
        personal.take(30).toList(),
      ),
      if (replay.length >= 6)
        _mix(
          'repeat',
          indonesian ? 'Sering diputar' : 'On repeat',
          replay.take(30).toList(),
        ),
    ];
  }

  /// Library indexes reflect explicit choices even for songs that are not
  /// eligible for recommendations. Unavailable imports stay in their source
  /// collections, never in a generated play queue.
  static List<MusicAlbum> smart({
    required AppLocalizations loc,
    required List<MusicTrack> history,
    required List<MusicTrack> favorites,
    required Iterable<List<MusicTrack>> playlists,
    required Map<String, int> playCounts,
    required List<MusicTrack> trending,
    required MusicTaste taste,
    required DateTime day,
  }) {
    final liked = _unique(favorites);
    final recent = _unique(history);
    final added =
        playlists
            .expand((tracks) => tracks)
            .where((track) => track.addedAt != null && track.isYouTube)
            .toList()
          ..sort((a, b) => b.addedAt!.compareTo(a.addedAt!));
    final library = _unique(
      recent.followedBy(liked).followedBy(playlists.expand((tracks) => tracks)),
    );
    final most =
        library.where((track) => (playCounts[track.id] ?? 0) > 0).toList()
          ..sort((a, b) => playCounts[b.id]!.compareTo(playCounts[a.id]!));
    final mixes = <MusicAlbum>[];
    void add(String id, String title, List<MusicTrack> tracks) {
      if (tracks.isNotEmpty) mixes.add(_mix(id, title, tracks));
    }

    add('liked', loc.discoveryLiked, liked);
    add('recent', loc.musicRecentPlays, recent);
    add('added', loc.discoveryRecentlyAdded, _unique(added));
    add('most', loc.discoveryMostPlayed, most);
    final related = trending.where(taste.includes).toList();
    add('indonesia', loc.discoveryIndonesia, related);
    if (!taste.useLibrary) return mixes;
    final candidates = library.where(taste.includes).toList();
    if (candidates.length >= 3) {
      mixes.addAll(
        build(
          history: recent,
          favorites: liked,
          playCounts: playCounts,
          day: day,
          indonesian: loc.localeName.startsWith('id'),
          taste: taste,
          suggestions: candidates.followedBy(related.take(10)),
        ),
      );
    }
    if (!mixes.any((mix) => mix.id == 'mix:repeat')) {
      final repeat = recent
          .where((t) => (playCounts[t.id] ?? 0) > 1 && taste.includes(t))
          .take(30)
          .toList();
      if (repeat.isNotEmpty)
        add(
          'repeat',
          loc.localeName.startsWith('id') ? 'Sering diputar' : 'On repeat',
          repeat,
        );
    }
    final artists = liked
        .where(taste.includes)
        .map(MusicTrendingService.artistKey)
        .toSet();
    final byArtist = _unique(
      related
          .followedBy(candidates)
          .where((t) => artists.contains(MusicTrendingService.artistKey(t))),
    );
    if (byArtist.length >= 2)
      add('artists', loc.discoveryArtistMix, byArtist.take(30).toList());
    final known = library.map((t) => t.id).toSet();
    final fresh = related.where((track) => !known.contains(track.id)).toList();
    final monday = DateTime.utc(day.year, day.month, day.day - day.weekday + 1);
    if (fresh.isNotEmpty && candidates.length >= 3) {
      add(
        'weekly',
        loc.discoveryWeekly,
        MusicRecommendationEngine.spreadByArtist(
          fresh,
          seed: monday.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay,
        ).take(20).toList(),
      );
    }
    final top = MusicRecommendationEngine.buildSpeedDial(
      history: recent,
      favorites: liked,
      playCounts: playCounts,
      taste: taste,
    );
    if (top.length >= 3) add('top', loc.discoveryTopSongs, top);
    return mixes;
  }
}
