import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';

void main() {
  group('RequestContentType', () {
    test('forCategory splits anime and film types', () {
      final anime = RequestContentType.forCategory(RequestCategory.anime);
      final film = RequestContentType.forCategory(RequestCategory.film);

      expect(anime, contains(RequestContentType.tv));
      expect(anime, contains(RequestContentType.animeMovie));
      expect(anime, isNot(contains(RequestContentType.movie)));
      expect(film, contains(RequestContentType.movie));
      expect(film, isNot(contains(RequestContentType.series)));
      expect(RequestContentType.forCategory(RequestCategory.series), [
        RequestContentType.series,
      ]);
      expect(RequestContentType.forCategory(RequestCategory.music), [
        RequestContentType.music,
      ]);
      expect(film, isNot(contains(RequestContentType.tv)));
    });

    test('legacy anime "movie" maps to animeMovie, film movie stays movie', () {
      expect(
        RequestContentType.fromName('movie', category: RequestCategory.anime),
        RequestContentType.animeMovie,
      );
      expect(
        RequestContentType.fromName('movie', category: RequestCategory.film),
        RequestContentType.movie,
      );
    });

    test('unknown and empty names fall back per category', () {
      expect(RequestContentType.fromName('nonsense'), RequestContentType.tv);
      expect(
        RequestContentType.fromName('', category: RequestCategory.film),
        RequestContentType.movie,
      );
      expect(RequestContentType.fromName(null), RequestContentType.tv);
    });
  });

  group('RequestCategory', () {
    test('defaults to anime so legacy docs stay readable', () {
      expect(RequestCategory.fromName(null), RequestCategory.anime);
      expect(RequestCategory.fromName(''), RequestCategory.anime);
      expect(RequestCategory.fromName('bogus'), RequestCategory.anime);
      expect(RequestCategory.fromName('film'), RequestCategory.film);
    });
  });

  group('ContentRequest', () {
    test('legacy series and status history survive migration without exposing workflow fields to submission', () {
      final request = ContentRequest.fromMap({
        'category': 'film',
        'type': 'series',
        'status': 'uploaded',
        'title': 'Nova',
        'notes': 'Season 2',
        'timeline': [
          {'status': 'approved', 'progress': 35, 'at': '2026-01-01T12:00:00Z'},
          {'status': 'inProgress', 'progress': 60},
          {'status': 'uploaded', 'progress': 100},
        ],
      }, 'old');
      expect(request.category, RequestCategory.series);
      expect(request.status, RequestStatus.completed);
      expect(request.progress, 100);
      expect(request.editable, isFalse);
      expect(request.timeline.map((event) => event.status), [
        RequestStatus.processing,
        RequestStatus.processing,
        RequestStatus.completed,
      ]);
      expect(request.timeline.first.at, DateTime.utc(2026, 1, 1, 12));
      expect(request.submissionFields()['notes'], 'Season 2');
      expect(request.submissionFields().keys, isNot(contains('votes')));
      expect(request.submissionFields().keys, isNot(contains('status')));
    });

    test('round-trips every field', () {
      const original = ContentRequest(
        id: 'r1',
        requesterId: 'u1',
        requesterName: 'Kuma',
        category: RequestCategory.film,
        title: 'Ne Zha 2',
        altTitle: 'Nezha: Mo tong nao hai',
        poster: 'https://poster.assetsy.de/x.jpg',
        type: RequestContentType.movie,
        count: 144,
        year: 2025,
        genre: 'Animation',
        creator: 'Jiaozi',
        releaseStatus: 'Finished',
        reason: 'Film ini sangat bagus dan ingin ditonton ulang',
        priority: RequestPriority.high,
        status: RequestStatus.processing,
        progress: 40,
        votes: 12,
        commentCount: 3,
      );

      final restored = ContentRequest.fromMap(original.toMap(), 'r1');

      expect(restored.category, RequestCategory.film);
      expect(restored.title, 'Ne Zha 2');
      expect(restored.altTitle, 'Nezha: Mo tong nao hai');
      expect(restored.type, RequestContentType.movie);
      expect(restored.count, 144);
      expect(restored.year, 2025);
      expect(restored.creator, 'Jiaozi');
      expect(restored.releaseStatus, 'Finished');
      expect(restored.priority, RequestPriority.high);
      expect(restored.status, RequestStatus.processing);
      expect(restored.progress, 40);
      expect(restored.votes, 12);
      expect(restored.isFilm, true);
    });

    test(
      'reads a LEGACY anime document with no category and old field names',
      () {
        final legacy = <String, dynamic>{
          'requesterId': 'u9',
          'requesterName': 'Otaku',
          'title': 'Frieren',
          'japaneseTitle': '葬送のフリーレン',
          'poster': 'https://img/frieren.jpg',
          'type': 'tv',
          'episodes': 28,
          'genre': 'Adventure',
          'studio': 'Madhouse',
          'airingStatus': 'Finished',
          'reason': 'Anime terbaik musim ini, tolong ditambahkan',
          'priority': 'high',
          'status': 'approved',
          'progress': 100,
          'votes': 42,
          'commentCount': 7,
        };

        final r = ContentRequest.fromMap(legacy, 'legacy1');

        expect(r.category, RequestCategory.anime);
        expect(r.isFilm, false);
        expect(r.altTitle, '葬送のフリーレン');
        expect(r.count, 28);
        expect(r.creator, 'Madhouse');
        expect(r.releaseStatus, 'Finished');
        expect(r.status, RequestStatus.processing);
        expect(r.type, RequestContentType.tv);
        expect(r.votes, 42);
      },
    );

    test('legacy anime movie document is not mistaken for a film request', () {
      final legacy = <String, dynamic>{
        'title': 'Suzume',
        'type': 'movie',
        'episodes': 1,
        'studio': 'CoMix Wave',
      };

      final r = ContentRequest.fromMap(legacy, 'legacy2');

      expect(r.category, RequestCategory.anime);
      expect(r.type, RequestContentType.animeMovie);
      expect(r.isFilm, false);
    });

    test('toMap writes both new and legacy keys for rule compatibility', () {
      const r = ContentRequest(
        id: 'x',
        requesterId: 'u',
        title: 'T',
        altTitle: 'ALT',
        count: 12,
        creator: 'C',
        releaseStatus: 'Airing',
      );

      final map = r.toMap();

      expect(map['altTitle'], 'ALT');
      expect(map['japaneseTitle'], 'ALT');
      expect(map['count'], 12);
      expect(map['episodes'], 12);
      expect(map['creator'], 'C');
      expect(map['studio'], 'C');
      expect(map['releaseStatus'], 'Airing');
      expect(map['airingStatus'], 'Airing');
      expect(map['category'], 'anime');
    });

    test('a document full of nulls and wrong types does not throw', () {
      final broken = <String, dynamic>{
        'requesterId': null,
        'title': null,
        'type': 42,
        'episodes': 'not a number',
        'progress': 9999,
        'votes': null,
        'category': 12,
      };

      final r = ContentRequest.fromMap(broken, 'broken');

      expect(r.title, '');
      expect(r.count, 0);
      expect(r.progress, 100);
      expect(r.votes, 0);
      expect(r.category, RequestCategory.anime);
    });
  });
}
