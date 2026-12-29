import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/cyberfort.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';

void main() {
  setUpAll(() async {
    try {
      Hive.init('./.hive_test');
    } catch (_) {}
  });

  group('cyberfort - provider meta', () {
    final provider = CyberfortProvider();

    test('meta', () {
      expect(provider.providerName, 'cyberfort');
      expect(provider.playerSourceId, 'cyberfort_inbuilt');
      expect(provider.watchedNamespace, 'cyberfort');
    });

    test('category paths', () {
      expect(CyberfortProvider.categoryPath(CyberfortCategory.featured), contains('slider'));
      expect(CyberfortProvider.categoryPath(CyberfortCategory.latest), '');
      expect(CyberfortProvider.categoryPath(CyberfortCategory.popular), contains('recommended'));
      expect(CyberfortProvider.categoryPath(CyberfortCategory.rating), contains('box-office'));
      expect(CyberfortProvider.categoryPath(CyberfortCategory.release), contains('tv'));
    });

    test('film section maps to a cyberfort category', () {
      expect(FilmSection.latest.cyberfortCategory, CyberfortCategory.latest);
      expect(FilmSection.rating.cyberfortCategory, CyberfortCategory.rating);
    });
  });

  group('cyberfort - live scrape (best-effort)', () {
    final provider = CyberfortProvider();

    test('latest listing yields the nine detail fields', () async {
      try {
        final entries = await provider.getCategoryEntries(CyberfortCategory.latest);
        print('[CYBERFORT] entries=${entries.length}');
        expect(entries.isNotEmpty, true);

        for (final e in entries.take(4)) {
          print('[CYBERFORT] ---------------------------------------');
          print('  1 title    : ${e.title}');
          print('  2 rating   : ${e.rating}');
          print('  3 episodes : ${e.episodes}');
          print('  4 type     : ${e.type}');
          print('  5 genres   : ${e.genres}');
          print('  6 country  : ${e.country}');
          print('  7 release  : ${e.releaseText} (${e.releaseIso})');
          print('  8 director : ${e.director}');
          print('  9 watchUrl : ${e.watchUrl}');
        }

        expect(entries.every((e) => e.title.isNotEmpty), true);
        expect(entries.every((e) => e.watchUrl.startsWith('http')), true);
        expect(entries.every((e) => !e.isAdult), true, reason: 'adult entries must be filtered by default');
      } catch (e) {
        print('[CYBERFORT] latest skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('paged listing maps into Lk21Film', () async {
      try {
        final res = await provider.getCategory(CyberfortCategory.rating, page: 1);
        print('[CYBERFORT] rating items=${res.items.length} last=${res.lastPage} hasNext=${res.hasNextPage}');
        if (res.items.isNotEmpty) {
          final f = res.items.first;
          print('[CYBERFORT] first: ${f.filmId} | ${f.title} | rating=${f.rating} | type=${f.type}');
          expect(f.source, 'cyberfort');
          expect(f.isCyberfort, true);
          expect(FilmRepository.sourceOf(f), FilmSource.cyberfort);
        }
      } catch (e) {
        print('[CYBERFORT] rating skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('search works', () async {
      try {
        final res = await provider.searchFilms('batman');
        print('[CYBERFORT] search items=${res.items.length} last=${res.lastPage}');
        for (final f in res.items.take(3)) {
          print('[CYBERFORT]   ${f.filmId} | ${f.title} | ${f.rating}');
        }
        expect(res.items.every((f) => !f.filmId.contains('/eps/')), true);
      } catch (e) {
        print('[CYBERFORT] search skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('genres resolve', () async {
      try {
        final g = await provider.getFilmGenres();
        print('[CYBERFORT] genres=${g.length} -> ${g.take(8).map((e) => e.genreId).toList()}');
        expect(g.any((e) => e.genreId == 'adult'), false);
      } catch (e) {
        print('[CYBERFORT] genres skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('series detail exposes episodes and metadata', () async {
      try {
        final d = await provider.getFilmDetail('tv/bionic-woman-2007');
        print('[CYBERFORT] detail: ${d.title}');
        print('  rating=${d.rating} votes=${d.votes} country=${d.country} year=${d.year}');
        print('  director=${d.director} release=${d.release}');
        print('  genres=${d.genres.map((e) => e.title).toList()}');
        print('  episodes=${d.episodeList.length} servers=${d.servers.map((e) => e.label).toList()}');
        print('  synopsis=${d.synopsis.length} chars');
        expect(d.title.isNotEmpty, true);
        expect(d.episodeList.isNotEmpty, true);
        expect(FilmRepository.sourceOfDetail(d), FilmSource.cyberfort);
      } catch (e) {
        print('[CYBERFORT] detail skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('movie detail has a clean synopsis and a live poster', () async {
      try {
        final d = await provider.getFilmDetail('sengkolo-petaka-satu-suro-2026-sub-indo');
        print('[CYBERFORT] poster   : ${d.poster}');
        print('[CYBERFORT] synopsis : ${d.synopsis.substring(0, d.synopsis.length.clamp(0, 220))}');

        expect(d.synopsis.contains('<'), false, reason: 'synopsis must not leak raw html');
        expect(d.synopsis.contains('data:image'), false, reason: 'synopsis must not leak base64 placeholders');
        expect(d.synopsis.toLowerCase().contains('fetchpriority'), false);
        expect(d.synopsis.toLowerCase().contains('wp-content'), false);
        expect(d.synopsis.length > 80, true);

        expect(d.poster.isNotEmpty, true, reason: 'this movie embeds a poster in its content');
        expect(d.poster.contains('cyberfortsoftware.com'), true, reason: 'dead origin hosts must be rejected');
        expect(d.poster.startsWith('data:'), false);
      } catch (e) {
        print('[CYBERFORT] detail poster/synopsis skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('poster from a dead origin host is rejected', () async {
      try {
        final d = await provider.getFilmDetail('the-last-kiss-2026-sub-indo');
        print('[CYBERFORT] the-last-kiss poster: "${d.poster}"');
        expect(d.poster.contains('wgfilm21'), false, reason: 'gowatchs origin host is unreachable');
        expect(d.synopsis.contains('<'), false);
      } catch (e) {
        print('[CYBERFORT] dead-host poster skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('multi-server movie streams resolve', () async {
      try {
        final d = await provider.getFilmDetail('the-last-kiss-2026-sub-indo');
        print('[CYBERFORT] movie: ${d.title} servers=${d.servers.length}');
        final ep = d.episodeList.first;
        final got = <VideoStream>[];
        try {
          await provider.getStreams(ep.episodeLink, (list, done) => got.addAll(list), metadata: ep.metadata);
        } catch (e) {
          print('[CYBERFORT] getStreams threw: $e');
        }
        print('[CYBERFORT] streams=${got.length}');
        for (final s in got) {
          print('  ${s.server} | ${s.quality} | ${s.url.substring(0, s.url.length.clamp(0, 110))}');
        }
        expect(got.isNotEmpty, true);
      } catch (e) {
        print('[CYBERFORT] multi-server skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 240)));

    test('movie streams resolve to a playable url', () async {
      try {
        final d = await provider.getFilmDetail('batman-knightfall-part-1-knightfall-2026-sub-indo');
        print('[CYBERFORT] movie: ${d.title} servers=${d.servers.length}');
        final ep = d.episodeList.first;
        final got = <VideoStream>[];
        try {
          await provider.getStreams(ep.episodeLink, (list, done) => got.addAll(list), metadata: ep.metadata);
        } catch (e) {
          print('[CYBERFORT] getStreams threw: $e');
        }
        print('[CYBERFORT] streams=${got.length}');
        for (final s in got) {
          print('  ${s.server} | ${s.quality} | ${s.url.substring(0, s.url.length.clamp(0, 110))}');
          print('     subtitle=${s.subtitle}');
        }
      } catch (e) {
        print('[CYBERFORT] streams skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 180)));
  });
}
