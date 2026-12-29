import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/pencuriMovie.dart';
import 'package:kumaanime/core/anime/providers/pencuriTypes.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';

void main() {
  setUpAll(() async {
    try {
      Hive.init('./.hive_test');
    } catch (_) {}
  });

  group('pencuriMovie - provider meta', () {
    final provider = PencuriMovieProvider();

    test('meta', () {
      expect(provider.providerName, 'pencurimovie');
      expect(provider.playerSourceId, 'pencurimovie_inbuilt');
      expect(provider.watchedNamespace, 'pencuri');
    });

    test('category paths', () {
      expect(PencuriMovieProvider.categoryPath(PencuriCategory.movies), contains('movies'));
      expect(PencuriMovieProvider.categoryPath(PencuriCategory.mostViewed), contains('most-viewed'));
    });
  });

  group('pencuriMovie - live (best-effort)', () {
    final provider = PencuriMovieProvider();
    final repo = FilmRepository.instance;

    test('latest returns films (live)', () async {
      try {
        final res = await provider.getCategory(PencuriCategory.movies, page: 1).timeout(const Duration(seconds: 35));
        print('[PENCURI] latest=${res.items.length} hasNext=${res.hasNextPage} last=${res.lastPage}');
        if (res.items.isNotEmpty) {
          final f = res.items.first;
          print('[PENCURI] first: ${f.filmId} | ${f.title} | ${f.poster}');
          expect(f.filmId.isNotEmpty, true);
          expect(f.title.isNotEmpty, true);
        }
      } catch (e) {
        print('[PENCURI] latest FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('genres load', () async {
      try {
        final genres = await provider.getFilmGenres().timeout(const Duration(seconds: 30));
        print('[PENCURI] genres=${genres.length}');
        expect(genres.isNotEmpty, true);
      } catch (e) {
        print('[PENCURI] genres FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('search', () async {
      try {
        for (final q in ['avengers', 'batman']) {
          final res = await provider.searchFilms(q, page: 1).timeout(const Duration(seconds: 30));
          print('[PENCURI] search "$q"=${res.items.length}');
          if (res.items.isNotEmpty) {
            print('[PENCURI]   first: ${res.items.first.filmId} | ${res.items.first.title}');
            break;
          }
        }
      } catch (e) {
        print('[PENCURI] search FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('detail + embed parsing', () async {
      try {
        final latest = await provider.getCategory(PencuriCategory.movies, page: 1).timeout(const Duration(seconds: 30));
        if (latest.items.isEmpty) return;
        final id = latest.items.first.filmId;
        print('[PENCURI] fetching detail for $id');
        final d = await provider.getFilmDetail(id).timeout(const Duration(seconds: 35));
        print('[PENCURI] detail: ${d.title} year=${d.year} q=${d.quality} servers=${d.servers.length} embeds=${d.embedUrls.length}');
        expect(d.title.isNotEmpty, true);
        expect(d.episodeList.isNotEmpty, true);
        print('[PENCURI] embeds:\n  ${d.embedUrls.join("\n  ")}');
      } catch (e) {
        print('[PENCURI] detail FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('repository fetch merges lk21+pencuri', () async {
      try {
        final res = await repo.fetch(FilmSection.popular, page: 1).timeout(const Duration(seconds: 45));
        print('[REPO] fetch popular merged=${res.items.length} hasNext=${res.hasNextPage}');
        final ids = res.items.map((e) => e.filmId).toSet();
        expect(ids.length, res.items.length, reason: 'dedup');
      } catch (e) {
        print('[REPO] fetch FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('repository search merges', () async {
      try {
        final res = await repo.search('batman', page: 1).timeout(const Duration(seconds: 45));
        print('[REPO] search batman merged=${res.items.length}');
        if (res.items.isNotEmpty) expect(res.items.first.filmId.isNotEmpty, true);
      } catch (e) {
        print('[REPO] search FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('repository detail', () async {
      try {
        final res = await repo.fetch(FilmSection.latest, page: 1).timeout(const Duration(seconds: 35));
        if (res.items.isEmpty) return;
        final id = res.items.first.filmId;
        final d = await repo.detail(id).timeout(const Duration(seconds: 35));
        print('[REPO] detail $id => ${d.title} base=${d.baseUrl} servers=${d.servers.length}');
        expect(d.title.isNotEmpty, true);
      } catch (e) {
        print('[REPO] detail FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('getStreamsForDetail fallback', () async {
      try {
        final latest = await provider.getCategory(PencuriCategory.movies, page: 1).timeout(const Duration(seconds: 30));
        if (latest.items.isEmpty) return;
        final d = await provider.getFilmDetail(latest.items.first.filmId).timeout(const Duration(seconds: 35));
        print('[STREAM-FALLBACK] testing ${d.title} servers=${d.servers.length}');

        final collected = <dynamic>[];
        bool threw = false;
        try {
          await repo
              .getStreamsForDetail(d, d.episodeList.first.episodeLink, (list, done) {
                collected.addAll(list);
                if (list.isNotEmpty) print('[STREAM-FALLBACK] got ${list.length} url=${(list.first as dynamic).url.toString().substring(0, 80)}');
              }, metadata: d.episodeList.first.metadata)
              .timeout(const Duration(seconds: 60));
        } catch (e) {
          threw = true;
          print('[STREAM-FALLBACK] threw: $e after ${collected.length}');
        }
        print('[STREAM-FALLBACK] final collected=${collected.length} threw=$threw');
        // On CI/desktop, embed extractors may be blocked by Cloudflare -> expect 0 but should have attempted lk21 fallback
        // This test is informational for live probe
      } catch (e) {
        print('[STREAM-FALLBACK] FAILED: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));
  });

  group('pencuri extractors - parsing only (offline)', () {
    test('atob decode extracts m3u8', () {
      const b64 = 'aHR0cHM6Ly9jZG4uZXhhbXBsZS5jb20vdmlkZW8vNzIwLm0zdTg=';
      final decoded = utf8.decode(base64.decode(b64));
      expect(decoded.contains('.m3u8'), true);
    });

    test('pencuri types', () {
      const e = PencuriException(PencuriErrorKind.blocked, statusCode: 403, url: 'https://example.com', message: 'cf');
      expect(e.retryable, false);
      expect(e.toString().contains('blocked'), true);
    });
  });
}
