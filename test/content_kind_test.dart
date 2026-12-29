import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';

void main() {
  group('deriveContentKind', () {
    test('an AniList anime movie is a movie, not an episode-based anime', () {
      // AniList returns type: ANIME for every anime; the movie signal is format.
      // Verified live against Media(id:199) -> type ANIME, format MOVIE.
      expect(
        deriveContentKind(databaseType: 'ANIME', databaseFormat: 'MOVIE', totalEpisodes: 1),
        ContentKind.movie,
      );
    });

    test('a TV anime stays anime', () {
      expect(
        deriveContentKind(databaseType: 'ANIME', databaseFormat: 'TV', totalEpisodes: 24),
        ContentKind.anime,
      );
    });

    test('format MUSIC is detected as music', () {
      expect(
        deriveContentKind(databaseType: 'ANIME', databaseFormat: 'MUSIC'),
        ContentKind.music,
      );
    });

    test('the old type-only behaviour still works', () {
      expect(deriveContentKind(databaseType: 'MOVIE'), ContentKind.movie);
      expect(deriveContentKind(databaseType: 'MUSIC'), ContentKind.music);
      expect(deriveContentKind(databaseType: 'TV'), ContentKind.anime);
    });

    test('an explicit isMovie always wins', () {
      expect(
        deriveContentKind(databaseType: 'ANIME', databaseFormat: 'TV', isMovie: true),
        ContentKind.movie,
      );
    });

    test('a music genre is still honoured when no format says so', () {
      expect(
        deriveContentKind(databaseType: 'ANIME', genres: ['Music']),
        ContentKind.music,
      );
    });

    test('nothing known degrades to anime rather than throwing', () {
      expect(deriveContentKind(), ContentKind.anime);
      expect(deriveContentKind(databaseType: null, databaseFormat: null), ContentKind.anime);
    });

    test('format is matched case-insensitively', () {
      expect(deriveContentKind(databaseFormat: 'movie'), ContentKind.movie);
      expect(deriveContentKind(databaseFormat: 'Movie'), ContentKind.movie);
    });
  });
}
