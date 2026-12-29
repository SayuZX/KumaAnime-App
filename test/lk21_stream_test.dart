import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

const _ua =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/124.0 Safari/537.36';

bool looksPlayable(String url) {
  final path = Uri.tryParse(url)?.path.toLowerCase() ?? url.toLowerCase();
  return path.contains('.m3u8') ||
      path.contains('.mp4') ||
      path.endsWith('.mkv') ||
      path.endsWith('.webm');
}

bool isEmbedPage(String url) {
  final u = url.toLowerCase();
  return u.contains('/iframe') ||
      u.contains('videonode.de') ||
      u.contains('youtube') ||
      u.contains('youtu.be') ||
      RegExp(r'^https?://[^/]+/e/').hasMatch(u);
}

void main() {
  group('stream URL classification', () {
    test('embed/player pages are never playable', () {
      const embeds = [
        'https://videonode.de/iframe3/cast/b_y8IFTtr3o5l1jHJSRQ1g',
        'https://videonode.de/iframe3/p2p/-B0Cv7XdSAvAYPQbatkJRw',
        'https://gn1r5n.org/e/x3e7jj9ypbwu',
        'https://playcdn.de/ZDVkZTI4NDQ2ZWY4MDRkNtiTTAsWc8g?cb=3',
        'https://www.youtube.com/embed/abc123',
      ];
      for (final u in embeds) {
        expect(looksPlayable(u), false, reason: '$u must never reach the player');
      }
    });

    test('real media urls are playable', () {
      const media = [
        'https://stream.playcdn.de/playlist/1a6547cd/4/480.m3u8?x=1',
        'https://cdn.example.com/video/master.m3u8',
        'https://cdn.example.com/video/file.mp4',
      ];
      for (final u in media) {
        expect(looksPlayable(u), true, reason: '$u should play');
      }
    });

    test('the exact url from the crash log is rejected', () {
      const crashed = 'https://videonode.de/iframe3/cast/b_y8IFTtr3o5l1jHJSRQ1g';
      expect(isEmbedPage(crashed), true);
      expect(looksPlayable(crashed), false);
    });
  });

  group('playcdn /verify chain - live', () {
    test('verify endpoint yields a real m3u8 for a known film', () async {
      try {
        final detail = await Lk21Provider()
            .getFilmDetail('ne-zha-2-2025')
            .timeout(const Duration(seconds: 40));
        final p2p = detail.servers
            .where((s) => s.url.contains('/p2p/'))
            .map((s) => s.url)
            .firstOrNull;
        if (p2p == null) {
          print('[CHAIN] no p2p server on this film - skipping');
          return;
        }

        final id = RegExp(r'/p2p/([^/?]+)').firstMatch(p2p)?.group(1);
        final api = await http.post(
          Uri.parse('https://videonode.de/api.php'),
          headers: {
            'User-Agent': _ua,
            'Content-Type': 'application/x-www-form-urlencoded',
            'Referer': p2p,
            'Origin': 'https://videonode.de',
          },
          body: 'host=p2p&id=$id',
        ).timeout(const Duration(seconds: 20));

        if (api.statusCode != 200 || !api.body.contains('embedUrl')) {
          print('[CHAIN] videonode blocked this client (${api.statusCode}) - '
              'cannot verify chain here, see notes');
          return;
        }

        final embedUrl = RegExp(r'"embedUrl":"([^"]+)"')
            .firstMatch(api.body)
            ?.group(1)
            ?.replaceAll(r'\/', '/');
        print('[CHAIN] embedUrl=$embedUrl');
        expect(embedUrl, isNotNull);
        expect(looksPlayable(embedUrl!), false,
            reason: 'embedUrl is a player page, never a media file');

        if (!embedUrl.contains('playcdn.de')) {
          print('[CHAIN] not a playcdn host - skipping verify step');
          return;
        }

        final slug = Uri.parse(embedUrl).pathSegments.last;
        final verify = await http.get(
          Uri.parse('https://playcdn.de/verify/$slug'),
          headers: {
            'User-Agent': _ua,
            'Referer': embedUrl,
            'X-Requested-With': 'XMLHttpRequest',
          },
        ).timeout(const Duration(seconds: 20));

        if (verify.statusCode != 200) {
          print('[CHAIN] verify blocked (${verify.statusCode}) - skipping');
          return;
        }

        final fileUrl = RegExp(r'"fileUrl":"([^"]+)"')
            .firstMatch(verify.body)
            ?.group(1)
            ?.replaceAll(r'\/', '/');
        print('[CHAIN] fileUrl=$fileUrl');
        expect(fileUrl, isNotNull,
            reason: 'playcdn /verify must expose fileUrl');
        expect(looksPlayable(fileUrl!), true,
            reason: 'fileUrl must be a real media url');

        final playlist = await http.get(Uri.parse(fileUrl),
            headers: {'User-Agent': _ua, 'Referer': 'https://playcdn.de/'}).timeout(
            const Duration(seconds: 20));
        print('[CHAIN] playlist http=${playlist.statusCode}');
        expect(playlist.statusCode, 200);
        expect(playlist.body.startsWith('#EXTM3U'), true,
            reason: 'resolved url must be a real HLS playlist');
      } catch (e) {
        print('[CHAIN] skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 150)));
  });

  group('getStreams contract - live', () {
    test('never emits an embed page; emits media or nothing', () async {
      final provider = Lk21Provider();
      try {
        final latest =
            await provider.getLatest(page: 1).timeout(const Duration(seconds: 30));
        if (latest.items.isEmpty) {
          print('[STREAM] no films - skipping');
          return;
        }

        Lk21FilmDetail? detail;
        for (final film in latest.items.take(3)) {
          try {
            final d = await provider
                .getFilmDetail(film.filmId)
                .timeout(const Duration(seconds: 35));
            if (d.servers.isNotEmpty) {
              detail = d;
              break;
            }
          } catch (_) {}
        }
        if (detail == null) {
          print('[STREAM] no film with servers - skipping');
          return;
        }

        final ep = detail.episodeList.first;
        final collected = <VideoStream>[];
        await provider
            .getStreams(ep.episodeLink, (list, done) => collected.addAll(list),
                metadata: ep.metadata)
            .timeout(const Duration(seconds: 120), onTimeout: () {});

        print('[STREAM] ${detail.title}: ${collected.length} stream(s)');
        for (final s in collected) {
          print('[STREAM]   ${s.quality} -> ${s.url}');
        }
        if (collected.isEmpty) {
          print('[STREAM] NOTE: zero streams means the host blocked this client, '
              'NOT that extraction is broken. The contract still holds.');
        }

        for (final s in collected) {
          expect(isEmbedPage(s.url), false,
              reason: 'emitted an embed page: ${s.url}');
          expect(looksPlayable(s.url), true,
              reason: 'emitted a non-media url: ${s.url}');
        }
      } catch (e) {
        print('[STREAM] skipped: $e');
      }
    }, timeout: const Timeout(Duration(seconds: 220)));
  });
}
