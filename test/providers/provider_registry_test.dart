import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/anikoto.dart';
import 'package:kumaanime/core/anime/providers/animeIndo.dart';
import 'package:kumaanime/core/anime/providers/anizone.dart';
import 'package:kumaanime/core/anime/providers/archiveCinema.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/pencuriMovie.dart';
import 'package:kumaanime/core/anime/providers/samehadaku.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/registry.dart';
import 'package:kumaanime/ui/models/sources.dart';

void main() {
  group('Modular Provider Registry & Resilience Engine', () {
    test('ConcurrencyLimiter enforces maxConcurrent bound', () async {
      final limiter = ConcurrencyLimiter(maxConcurrent: 2);
      var active = 0;
      var peak = 0;

      final results = await limiter.mapBounded(
        List.generate(8, (i) => i),
        (i) async {
          active++;
          if (active > peak) peak = active;
          await Future<void>.delayed(const Duration(milliseconds: 25));
          active--;
          return i * 2;
        },
      );

      expect(peak, lessThanOrEqualTo(2));
      expect(results, equals([0, 2, 4, 6, 8, 10, 12, 14]));
    });

    test('ResponseCache caches TTL entries and deduplicates in-flight calls', () async {
      final cache = ResponseCache(maxEntries: 4);
      var calls = 0;

      final futures = List.generate(
        5,
        (_) => cache.getOrLoad<String>(
          'k1',
          () async {
            calls++;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            return 'payload';
          },
          ttl: const Duration(seconds: 10),
        ),
      );
      final out = await Future.wait(futures);
      expect(out, everyElement('payload'));
      expect(calls, 1);

      final second = await cache.getOrLoad<String>(
        'k1',
        () async {
          calls++;
          return 'other';
        },
      );
      expect(second, 'payload');
      expect(calls, 1);
      expect(cache.hits, greaterThanOrEqualTo(1));
    });

    test('Late responses cannot overwrite a newer forced refresh', () async {
      final cache = ResponseCache();
      final pending = Completer<String>();
      final first = cache.getOrLoad('query', () => pending.future);
      final joined = cache.getOrLoad('query', () async => 'unexpected');
      final refreshed = await cache.getOrLoad(
        'query',
        () async => 'new',
        forceRefresh: true,
      );
      expect(refreshed, 'new');

      pending.complete('old');
      expect(await first, 'old');
      expect(await joined, 'old');
      expect(cache.get<String>('query'), 'new');
    });

    test('Completing a superseded load leaves the refresh available to join', () async {
      final cache = ResponseCache();
      final first = Completer<String>();
      final next = Completer<String>();
      final original = cache.getOrLoad('query', () => first.future);
      final refresh = cache.getOrLoad('query', () => next.future, forceRefresh: true);
      first.complete('old');
      expect(await original, 'old');

      final joined = cache.getOrLoad('query', () async => 'unexpected');
      next.complete('new');
      expect(await refresh, 'new');
      expect(await joined, 'new');
    });

    test('A failed shared load releases its key for a subsequent retry', () async {
      final cache = ResponseCache();
      final pending = Completer<String>();
      final first = cache.getOrLoad('query', () => pending.future);
      final joined = cache.getOrLoad('query', () async => 'unexpected');
      final failures = Future.wait([
        expectLater(first, throwsStateError),
        expectLater(joined, throwsStateError),
      ]);
      pending.completeError(StateError('Unavailable'));
      await failures;
      expect(await cache.getOrLoad('query', () async => 'retry'), 'retry');
    });

    test('ProviderHealthMonitor tracks latency, opens circuit on 3 failures, and ranks', () {
      final health = ProviderHealthMonitor.instance;
      health.reset();

      health.recordSuccess('fast_live', const Duration(milliseconds: 200));
      health.recordSuccess('slow_live', const Duration(milliseconds: 5000));
      health.recordFailure('broken_src', Exception('403'));
      health.recordFailure('broken_src', Exception('403'));
      health.recordFailure('broken_src', Exception('403'));

      expect(health.isCircuitOpen('broken_src'), isTrue);
      expect(health.snapshot('fast_live').status, ProviderHealthStatus.healthy);

      final ranked = health.rank(
        ['broken_src', 'slow_live', 'fast_live'],
        excludeCircuitOpen: true,
      );
      expect(ranked, equals(['fast_live', 'slow_live']));
      health.reset();
    });

    test('MetadataNormalizer cleans titles, ranks quality/subtitles, and deduplicates', () {
      expect(
        MetadataNormalizer.cleanTitle('Nonton Film Inception (2010) Subtitle Indonesia'),
        'Inception (2010)',
      );
      expect(MetadataNormalizer.isIndonesianSubtitle('https://cdn.example/subs/id_indo.srt'), isTrue);
      expect(MetadataNormalizer.qualityScore('1080p'), greaterThan(MetadataNormalizer.qualityScore('720p')));

      final dedupedFilms = MetadataNormalizer.deduplicateAndMergeFilms([
        Lk21Film(filmId: '1', title: 'Inception (2010)', poster: '', source: 'lk21'),
        Lk21Film(
          filmId: '2',
          title: 'Nonton Film Inception 2010 Sub Indo',
          poster: 'https://img.test/inception.jpg',
          rating: 8.8,
          year: 2010,
          genres: const ['Sci-Fi'],
          source: 'pencuri',
        ),
      ]);
      expect(dedupedFilms.length, 1);
      expect(dedupedFilms.first.poster, 'https://img.test/inception.jpg');
      expect(dedupedFilms.first.rating, 8.8);
      expect(dedupedFilms.first.genres, contains('Sci-Fi'));

      final rankedStreams = MetadataNormalizer.normalizeAndDeduplicateStreams([
        VideoStream(quality: '360p', url: 'https://cdn/360.mp4', server: 'A', backup: true),
        VideoStream(quality: '720p', url: 'https://cdn/720.mp4', server: 'B', backup: false),
        VideoStream(quality: '720p', url: 'https://cdn/720.mp4', server: 'B', backup: false),
        VideoStream(
          quality: '1080p',
          url: 'https://cdn/1080.mp4',
          server: 'C',
          backup: false,
          subtitle: 'https://cdn/indo.srt',
        ),
      ]);
      expect(rankedStreams.length, 3);
      expect(rankedStreams.first.quality, '1080p');
      expect(rankedStreams.last.backup, isTrue);

      final switched = ProviderRegistry.instance.nextBestServer(
        rankedStreams,
        failedUrls: {'https://cdn/1080.mp4'},
      );
      expect(switched?.url, 'https://cdn/720.mp4');
    });

    test('An undated film enriches the first match without merging remakes', () {
      final results = MetadataNormalizer.deduplicateAndMergeFilms([
        Lk21Film(filmId: 'a', title: 'Dune', year: 1984, poster: '', source: 'lk21'),
        Lk21Film(filmId: 'b', title: 'Dune', year: 2021, poster: 'new', source: 'lk21'),
        Lk21Film(filmId: 'c', title: 'Dune', poster: 'original', source: 'pencuri'),
      ]);
      expect(results.map((film) => (film.year, film.poster)), [(1984, 'original'), (2021, 'new')]);
    });

    test('SourceManager bootstraps all inbuilt providers including new live sources', () {
      final reg = SourceManager.instance.registry;
      expect(reg.contains('otakudesu'), isTrue);
      expect(reg.contains('samehadaku'), isTrue);
      expect(reg.contains('animeindo'), isTrue);
      expect(reg.contains('anizone'), isTrue);
      expect(reg.contains('anikoto'), isTrue);
      expect(reg.contains('animegg'), isTrue);
      expect(reg.contains('lk21'), isTrue);
      expect(reg.contains('pencurimovie'), isTrue);
      expect(reg.contains('archive'), isTrue);
      expect(reg.contains('cyberfort'), isTrue);
      expect(() => getClass('cyberfort_inbuilt'), returnsNormally);
      expect(() => getClass('samehadaku_inbuilt'), returnsNormally);
      expect(() => getClass('animeindo_inbuilt'), returnsNormally);
      expect(() => getClass('archive_inbuilt'), returnsNormally);
    });
  });

  group('Live Provider Verification (Real Network, Zero Dummy Sources)', () {
    test('Samehadaku live search -> detail -> real Blogger/direct streams', () async {
      final provider = SamehadakuProvider();
      final results = await provider.searchAnime('one piece');
      expect(results, isNotEmpty);

      final detail = await provider.getDetail(results.first.animeId);
      expect(detail.title, isNotEmpty);
      expect(detail.episodeList, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(detail.episodeList.first.episodeLink, (list, _) {
        streams.addAll(list);
      });
      expect(streams, isNotEmpty);
      expect(streams.first.url, startsWith('http'));
    }, timeout: const Timeout(Duration(seconds: 45)));

    test('AnimeIndo live search -> detail -> real B-TUBE/CEPAT streams', () async {
      final provider = AnimeIndoProvider();
      final results = await provider.searchAnime('naruto');
      expect(results, isNotEmpty);

      final detail = await provider.getDetail(results.first.animeId);
      expect(detail.title, isNotEmpty);
      expect(detail.episodeList, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(detail.episodeList.first.episodeLink, (list, _) {
        streams.addAll(list);
      });
      expect(streams, isNotEmpty);
      expect(streams.first.url, startsWith('http'));
    }, timeout: const Timeout(Duration(seconds: 45)));

    test('ArchiveCinema live browse -> detail -> direct MP4 streams & subtitles', () async {
      final provider = ArchiveCinemaProvider();
      final page = await provider.getCategory(ArchiveCategory.featured, rows: 5);
      expect(page.items, isNotEmpty);

      final detail = await provider.getFilmDetail(page.items.first.filmId);
      expect(detail.title, isNotEmpty);
      expect(detail.episodeList, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(
        detail.episodeList.first.episodeLink,
        (list, _) => streams.addAll(list),
        metadata: detail.episodeList.first.metadata,
      );
      expect(streams, isNotEmpty);
      expect(streams.first.url, contains('archive.org/download/'));
    }, timeout: const Timeout(Duration(seconds: 35)));

    test('Existing live providers respond with real catalog items', () async {
      final otaku = await OtakuDesu().getOngoing();
      expect(otaku.items, isNotEmpty);

      final anizone = await AniZone().search('naruto');
      expect(anizone, isNotEmpty);

      final anikoto = await Anikoto().search('naruto');
      expect(anikoto, isNotEmpty);

      final lk21 = await Lk21Provider().getCategory(Lk21Category.popular, page: 1);
      expect(lk21.items, isNotEmpty);

      final pencuri = await PencuriMovieProvider().getCategory(PencuriCategory.mostViewed, page: 1);
      expect(pencuri.items, isNotEmpty);
    }, timeout: const Timeout(Duration(seconds: 60)));
  });
}
