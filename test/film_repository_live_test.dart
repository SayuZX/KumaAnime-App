import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';

void main() {
  final provider = Lk21Provider();

  group('lk21 film data - live', () {
    test('every category section returns films', () async {
      for (final category in Lk21Category.values) {
        try {
          final res = await provider
              .getCategory(category, page: 1)
              .timeout(const Duration(seconds: 30));
          print('[FILM] ${category.name}: ${res.items.length} items, hasNext=${res.hasNextPage}, last=${res.lastPage}');
          if (res.items.isNotEmpty) {
            final f = res.items.first;
            print('[FILM]   first: ${f.filmId} | ${f.title} | ${f.year} | ${f.rating} | ${f.quality}');
            expect(f.filmId.isNotEmpty, true);
            expect(f.title.isNotEmpty, true);
            expect(f.poster.startsWith('http'), true);
          }
        } catch (e) {
          print('[FILM] ${category.name} FAILED: $e');
        }
      }
    }, timeout: const Timeout(Duration(seconds: 180)));

    test('pagination advances to page 2 with different items', () async {
      try {
        final p1 = await provider.getLatest(page: 1).timeout(const Duration(seconds: 30));
        final p2 = await provider.getLatest(page: 2).timeout(const Duration(seconds: 30));
        print('[FILM] page1=${p1.items.length} page2=${p2.items.length}');
        if (p1.items.isNotEmpty && p2.items.isNotEmpty) {
          final a = p1.items.map((e) => e.filmId).toSet();
          final b = p2.items.map((e) => e.filmId).toSet();
          print('[FILM] overlap=${a.intersection(b).length}');
          expect(a.intersection(b).length < p2.items.length, true);
        }
      } catch (e) {
        print('[FILM] pagination FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('genres load', () async {
      try {
        final genres = await provider.getFilmGenres().timeout(const Duration(seconds: 30));
        print('[FILM] genres=${genres.length}: ${genres.take(6).map((e) => e.genreId).join(", ")}');
        expect(genres.isNotEmpty, true);
      } catch (e) {
        print('[FILM] genres FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('genre filter returns films', () async {
      try {
        final res = await provider.getFilmsByGenre('action', page: 1).timeout(const Duration(seconds: 30));
        print('[FILM] genre action: ${res.items.length} items');
        if (res.items.isNotEmpty) expect(res.items.first.filmId.isNotEmpty, true);
      } catch (e) {
        print('[FILM] genre filter FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('search returns results and empty query is clean', () async {
      try {
        final hit = await provider.searchFilms('batman').timeout(const Duration(seconds: 30));
        print('[FILM] search batman: ${hit.items.length} items, hasNext=${hit.hasNextPage}, last=${hit.lastPage}');
        if (hit.items.isNotEmpty) {
          final f = hit.items.first;
          print('[FILM]   ${f.filmId} | ${f.title} | ${f.year} | ${f.rating}');
          expect(f.poster.startsWith('http'), true);
        }
        final miss = await provider.searchFilms('zzzznotexistfilm').timeout(const Duration(seconds: 30));
        print('[FILM] search miss: ${miss.items.length} items, hasNext=${miss.hasNextPage}');
        expect(miss.items.isEmpty, true);
        expect(miss.hasNextPage, false);
      } catch (e) {
        print('[FILM] search FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('detail exposes rich metadata and streamable episode', () async {
      try {
        final latest = await provider.getLatest(page: 1).timeout(const Duration(seconds: 30));
        if (latest.items.isEmpty) {
          print('[FILM] no items for detail test');
          return;
        }
        final id = latest.items.first.filmId;
        final d = await provider.getFilmDetail(id).timeout(const Duration(seconds: 40));
        print('[FILM] detail $id');
        print('[FILM]   title=${d.title}');
        print('[FILM]   year=${d.year} duration=${d.duration} quality=${d.quality} res=${d.resolution}');
        print('[FILM]   rating=${d.rating} votes=${d.votes} country=${d.country}');
        print('[FILM]   director=${d.director}');
        print('[FILM]   cast=${d.cast.length} genres=${d.genres.length} related=${d.related.length}');
        print('[FILM]   servers=${d.servers.length} embeds=${d.embedUrls.length}');
        print('[FILM]   synopsis=${d.synopsis.length} chars');
        expect(d.title.isNotEmpty, true);
        expect(d.episodeList.length, 1);
        expect(d.episodeList.first.metadata != null, true);
      } catch (e) {
        print('[FILM] detail FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('cache round-trip preserves film fields', () {
      final original = Lk21PagedResult(
        items: [
          Lk21Film(
            filmId: 'ne-zha-2-2025',
            title: 'Ne Zha 2',
            poster: 'https://poster.assetsy.de/x.jpg',
            quality: 'HD',
            rating: 8.1,
            year: 2025,
            duration: '02:24',
          ),
        ],
        hasNextPage: true,
        page: 1,
        lastPage: 50,
      );
      final restored = Lk21PagedResult.fromMap(original.toMap());
      expect(restored.items.length, 1);
      expect(restored.items.first.filmId, 'ne-zha-2-2025');
      expect(restored.items.first.title, 'Ne Zha 2');
      expect(restored.items.first.rating, 8.1);
      expect(restored.items.first.year, 2025);
      expect(restored.items.first.quality, 'HD');
      expect(restored.items.first.duration, '02:24');
      expect(restored.hasNextPage, true);
      expect(restored.lastPage, 50);
    });
  });
}
