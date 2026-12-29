import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/anidb.dart';
import 'package:kumaanime/core/anime/providers/anikoto.dart';
import 'package:kumaanime/core/anime/providers/animegg.dart';
import 'package:kumaanime/core/anime/providers/animeonsen.dart';
import 'package:kumaanime/core/anime/providers/animepahe.dart';
import 'package:kumaanime/core/anime/providers/anizone.dart';
import 'package:kumaanime/core/anime/providers/cyberfort.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/pencuriMovie.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/core/database/subsource/subsource.dart';
import 'package:kumaanime/models/subtitle.dart';
import 'package:kumaanime/services/subtitle_service.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';

void main() {
  setUpAll(() async {
    try {
      Hive.init('./.hive_test');
    } catch (_) {}
  });

  group('StreamResilience unit checks', () {
    test('unescapes HTML entities and JSON slashes cleanly', () {
      const raw = r'https:\/\/rr1.googlevideo.com\/videoplayback?a=1&amp;b=2&#038;c=3';
      expect(
        StreamResilience.unescapeUrl(raw),
        'https://rr1.googlevideo.com/videoplayback?a=1&b=2&c=3',
      );
    });

    test('rejects embed pages and accepts playable media URLs', () {
      expect(StreamResilience.isLikelyPlayableUrl('https://videonode.de/iframe3/p2p/abc'), false);
      expect(StreamResilience.isLikelyPlayableUrl('https://streamtape.com/e/abc123'), false);
      expect(StreamResilience.isLikelyPlayableUrl('https://www.youtube.com/embed/xyz'), false);
      expect(StreamResilience.isLikelyPlayableUrl('https://cdn.example.com/hls/master.m3u8?t=1'), true);
      expect(StreamResilience.isLikelyPlayableUrl('https://rr1.googlevideo.com/videoplayback?itag=22'), true);
      expect(StreamResilience.isLikelyPlayableUrl('https://s247.vidcache.net/play/abc/video.mp4'), true);
    });
  });

  group('Live E2E verification — Anime Providers', () {
    test('AniZone: search -> episodes -> stream -> validate m3u8 & ASS subtitle', () async {
      final provider = AniZone();
      final results = await provider.search('Naruto');
      print('[LIVE][ANIZONE] search=${results.length} first=${results.isNotEmpty ? results.first : null}');
      expect(results, isNotEmpty);

      final alias = results.first['alias']!;
      final episodes = await provider.getAnimeEpisodeLink(alias);
      print('[LIVE][ANIZONE] episodes=${episodes.length} first=${episodes.isNotEmpty ? episodes.first : null}');
      expect(episodes, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(episodes.first['episodeLink'] as String, (list, done) {
        streams.addAll(list);
      });
      print('[LIVE][ANIZONE] streams=${streams.length} first=${streams.isNotEmpty ? streams.first.url : null} sub=${streams.isNotEmpty ? streams.first.subtitle : null}');
      expect(streams, isNotEmpty);

      final ok = await StreamResilience.validateStream(streams.first);
      expect(ok, true, reason: 'AniZone m3u8 must be live & playable');

      final master = await parseMasterPlaylist(
        streams.first.url,
        customHeader: streams.first.customHeaders,
      );
      print('[LIVE][ANIZONE] HLS variants=${master.qualityStreams.length} audio=${master.audioStreams.length}');
      expect(master.qualityStreams, isNotEmpty);

      if (streams.first.subtitle != null) {
        final subs = await SubtitleService().loadAndParseSubtitle(
          SubtitleTrack(
            language: 'English',
            url: streams.first.subtitle!,
            format: streams.first.subtitleFormat ?? 'ass',
          ),
          headers: streams.first.customHeaders,
        );
        print('[LIVE][ANIZONE] parsed subtitle cues=${subs.length}');
        expect(subs, isNotEmpty);
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('Anikoto (Megaplay AES-CBC): search -> episodes -> stream -> validate m3u8 & VTT subtitle', () async {
      final provider = Anikoto();
      final results = await provider.search('Naruto');
      print('[LIVE][ANIKOTO] search=${results.length} first=${results.isNotEmpty ? results.first : null}');
      expect(results, isNotEmpty);

      final episodes = await provider.getAnimeEpisodeLink(results.first['alias']!);
      print('[LIVE][ANIKOTO] episodes=${episodes.length}');
      expect(episodes, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(
        episodes.first['episodeLink'] as String,
        (list, done) => streams.addAll(list),
        metadata: episodes.first['metadata'] as String?,
      );
      print('[LIVE][ANIKOTO] streams=${streams.length} first=${streams.isNotEmpty ? streams.first.url : null} sub=${streams.isNotEmpty ? streams.first.subtitle : null}');
      expect(streams, isNotEmpty);

      final ok = await StreamResilience.validateStream(streams.first);
      expect(ok, true, reason: 'Anikoto/Megaplay decrypted m3u8 must be playable');

      if (streams.first.subtitle != null) {
        final subs = await SubtitleService().loadAndParseSubtitle(
          SubtitleTrack(
            language: 'English',
            url: streams.first.subtitle!,
            format: streams.first.subtitleFormat ?? 'vtt',
          ),
          headers: streams.first.customHeaders,
        );
        print('[LIVE][ANIKOTO] parsed subtitle cues=${subs.length}');
        expect(subs, isNotEmpty);
      }
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('AnimEgg: search -> episodes -> stream -> validate direct MP4', () async {
      final provider = Animegg();
      final results = await provider.search('Naruto');
      print('[LIVE][ANIMEGG] search=${results.length}');
      expect(results, isNotEmpty);

      final episodes = await provider.getAnimeEpisodeLink(results.first['alias']!);
      print('[LIVE][ANIMEGG] episodes=${episodes.length}');
      expect(episodes, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(
        episodes.first['episodeLink'] as String,
        (list, done) => streams.addAll(list),
      );
      print('[LIVE][ANIMEGG] streams=${streams.length} first=${streams.isNotEmpty ? streams.first.url : null}');
      expect(streams, isNotEmpty);

      final ok = await StreamResilience.validateStream(
        streams.first,
        timeout: const Duration(seconds: 15),
      );
      expect(ok, true, reason: 'AnimEgg direct MP4 must be playable');
    }, timeout: const Timeout(Duration(seconds: 120)));

    test('OtakuDesu (Sub Indo): ongoing -> detail -> streams (DesuStream + Filedon) -> validate live MP4s', () async {
      final provider = OtakuDesu();
      final ongoing = await provider.getOngoing(page: 1);
      print('[LIVE][OTAKUDESU] ongoing=${ongoing.items.length} base=${provider.baseUrl}');
      expect(ongoing.items, isNotEmpty);

      final detail = await provider.getDetail(ongoing.items.first.animeId);
      print('[LIVE][OTAKUDESU] detail="${detail.title}" eps=${detail.episodeList.length}');
      expect(detail.episodeList, isNotEmpty);

      final streams = <VideoStream>[];
      await provider.getStreams(
        detail.episodeList.first.episodeLink,
        (list, done) => streams.addAll(list),
      );
      print('[LIVE][OTAKUDESU] streams=${streams.length}');
      for (final s in streams) {
        print('  -> ${s.server} | ${s.quality} | ${s.url.substring(0, s.url.length.clamp(0, 90))}');
        expect(s.url.contains('&amp;'), false, reason: 'URL must not contain unescaped &amp;');
      }
      expect(streams, isNotEmpty);

      final firstValid = await StreamResilience.validateStream(streams.first);
      expect(firstValid, true, reason: 'Top-ranked OtakuDesu stream must validate live');
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('EnglishSource parallel aggregation resolves multi-provider streams fast', () async {
      final source = EnglishSource();
      final streams = <VideoStream>[];
      final sw = Stopwatch()..start();
      await source.getStreams('20::1::Naruto', (list, done) {
        if (list.isNotEmpty) {
          streams
            ..clear()
            ..addAll(list);
        }
      });
      sw.stop();
      print('[LIVE][ENGLISH-AGG] resolved ${streams.length} streams in ${sw.elapsedMilliseconds}ms');
      for (final s in streams) {
        print('  -> ${s.serverId} | ${s.server} | ${s.quality} | ${s.url.substring(0, s.url.length.clamp(0, 80))}');
      }
      expect(streams, isNotEmpty);
    }, timeout: const Timeout(Duration(seconds: 60)));

    test('Blocked/dead providers fail cleanly without hanging', () async {
      final anidbRes = await AniDB().search('Naruto');
      expect(anidbRes, isEmpty);

      final onsenRes = await AnimeOnsen().search('Naruto');
      expect(onsenRes, isA<List>());

      try {
        await AnimePahe().search('Naruto');
      } catch (e) {
        print('[LIVE][ANIMEPAHE] clean fail: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 45)));
  });

  group('Live E2E verification — Movie Providers & SubSource', () {
    test('LK21: latest -> detail -> stream -> validate', () async {
      final lk21 = Lk21Provider();
      final latest = await lk21.getLatest(page: 1);
      expect(latest.items, isNotEmpty);

      final streams = <VideoStream>[];
      for (final film in latest.items.take(3)) {
        try {
          final detail = await lk21.getFilmDetail(film.filmId);
          if (detail.servers.isEmpty) continue;
          await lk21.getStreams(
            detail.episodeList.first.episodeLink,
            (l, done) => streams.addAll(l),
            metadata: detail.episodeList.first.metadata,
          );
          if (streams.isNotEmpty) {
            print('[LIVE][LK21] "${detail.title}" -> ${streams.length} stream(s), first=${streams.first.url}');
            break;
          }
        } catch (_) {}
      }
      expect(streams, isNotEmpty);
      expect(await StreamResilience.validateStream(streams.first), true);
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('PencuriMovie: latest -> detail -> stream -> validate', () async {
      final pencuri = PencuriMovieProvider();
      final latest = await pencuri.getCategory(PencuriCategory.movies, page: 1);
      expect(latest.items, isNotEmpty);

      final streams = <VideoStream>[];
      for (final film in latest.items.take(3)) {
        try {
          final detail = await pencuri.getFilmDetail(film.filmId);
          if (detail.servers.isEmpty) continue;
          await pencuri.getStreams(
            detail.episodeList.first.episodeLink,
            (l, done) => streams.addAll(l),
            metadata: detail.episodeList.first.metadata,
          );
          if (streams.isNotEmpty) {
            print('[LIVE][PENCURI] "${detail.title}" -> ${streams.length} stream(s), first=${streams.first.url}');
            break;
          }
        } catch (_) {}
      }
      expect(streams, isNotEmpty);
      expect(await StreamResilience.validateStream(streams.first), true);
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('Cyberfort: detail -> stream -> validate & subtitle parse', () async {
      final cyber = CyberfortProvider();
      final detail = await cyber.getFilmDetail('batman-knightfall-part-1-knightfall-2026-sub-indo');
      final streams = <VideoStream>[];
      await cyber.getStreams(
        detail.episodeList.first.episodeLink,
        (l, done) => streams.addAll(l),
        metadata: detail.episodeList.first.metadata,
      );
      print('[LIVE][CYBERFORT] "${detail.title}" -> ${streams.length} stream(s), sub=${streams.isNotEmpty ? streams.first.subtitle : null}');
      expect(streams, isNotEmpty);
      expect(await StreamResilience.validateStream(streams.first), true);
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('FilmRepository cross-source fallback resolves streams when primary fails', () async {
      final repo = FilmRepository.instance;
      final d = await repo.cyberfortProvider.getFilmDetail('batman-knightfall-part-1-knightfall-2026-sub-indo');
      final streams = <VideoStream>[];
      await repo.getStreamsForDetail(
        d,
        d.episodeList.first.episodeLink,
        (l, done) => streams.addAll(l),
        metadata: d.episodeList.first.metadata,
      );
      expect(streams, isNotEmpty);
    }, timeout: const Timeout(Duration(seconds: 90)));

    test('SubSourceApi resolves both anime & movie subtitles', () async {
      final api = SubSourceApi();
      final movieResults = await api.searchMedia('The Batman');
      expect(movieResults, isNotEmpty);
      final subs = await api.getSubtitlesForResult(movieResults.first);
      print('[LIVE][SUBSOURCE] "${movieResults.first.title}" (${movieResults.first.link}) -> ${subs.length} subtitles');
      expect(subs, isNotEmpty);
    }, timeout: const Timeout(Duration(seconds: 45)));
  });
}
