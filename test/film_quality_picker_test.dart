import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';

/// Mirrors the rule the player uses: when a stream is a MEDIA playlist there is
/// only one parsed quality, so the genuine choice is between resolved servers.
bool qualityFromServers(
  List<QualityStream> qualities,
  List<VideoStream> streams,
) =>
    qualities.length <= 1 && streams.length > 1;

int rank(String label) {
  final m = RegExp(r'(\d{3,4})p').firstMatch(label);
  if (m != null) return int.tryParse(m.group(1)!) ?? 0;
  if (label.toLowerCase().contains('multi')) return 10000;
  return 0;
}

VideoStream _s(String quality, String server, String url) => VideoStream(
      quality: quality,
      url: url,
      server: server,
      backup: false,
    );

void main() {
  group('film quality picker source', () {
    test('a media playlist with several servers picks from the servers', () {
      // What lk21 actually returns: playcdn serves /playlist/<hash>/1/0.m3u8,
      // a media playlist, so parsing yields exactly one "default" quality.
      final qualities = [
        QualityStream(
            url: 'https://stream.playcdn.de/playlist/h/1/0.m3u8?x=1',
            resolution: 'default',
            quality: 'LK21 P2P'),
      ];
      final streams = [
        _s('LK21 P2P', 'p2p', 'https://stream.playcdn.de/playlist/h/1/0.m3u8'),
        _s('TURBOVIP 1080p', 'turbovip', 'https://e57.etvp.cc/uploads/x.mp4'),
      ];
      expect(qualityFromServers(qualities, streams), true);
    });

    test('a real master playlist keeps using its own variants', () {
      final qualities = [
        QualityStream(url: 'a.m3u8', resolution: '1920x1080', quality: '1080p'),
        QualityStream(url: 'b.m3u8', resolution: '1280x720', quality: '720p'),
      ];
      final streams = [_s('auto', 'p2p', 'master.m3u8')];
      expect(qualityFromServers(qualities, streams), false);
    });

    test('a single server with a single quality has nothing to choose', () {
      final qualities = [
        QualityStream(url: 'a.m3u8', resolution: 'default', quality: 'LK21 P2P'),
      ];
      final streams = [_s('LK21 P2P', 'p2p', 'a.m3u8')];
      expect(qualityFromServers(qualities, streams), false,
          reason: 'one stream means the normal single-row sheet is correct');
    });
  });

  group('ordering', () {
    test('higher resolutions sort first, multi-variant on top', () {
      final streams = [
        _s('480p [P2P]', 'p2p', 'a'),
        _s('TURBOVIP 1080p', 'turbovip', 'b'),
        _s('720p [CAST]', 'cast', 'c'),
        _s('TURBOVIP Auto [Multi]', 'turbovip', 'd'),
      ];
      streams.sort((a, b) => rank(b.quality).compareTo(rank(a.quality)));
      expect(
        streams.map((s) => s.quality).toList(),
        [
          'TURBOVIP Auto [Multi]',
          'TURBOVIP 1080p',
          '720p [CAST]',
          '480p [P2P]',
        ],
      );
    });

    test('unlabelled servers sink to the bottom but are kept', () {
      final streams = [
        _s('LK21 P2P', 'p2p', 'a'),
        _s('1080p [HYDRAX]', 'hydrax', 'b'),
      ];
      streams.sort((a, b) => rank(b.quality).compareTo(rank(a.quality)));
      expect(streams.first.quality, '1080p [HYDRAX]');
      expect(streams.length, 2, reason: 'nothing may be dropped');
    });
  });

  group('playcdn label parsing', () {
    test('the real /1/0.m3u8 url yields no fake resolution', () {
      // Verified live: playcdn returns byte-identical segments for
      // /360.m3u8, /480.m3u8, /720.m3u8 and /1080.m3u8, so the path number is
      // NOT a resolution and "0" must never be shown as "0p".
      const url = 'https://stream.playcdn.de/playlist/hash/1/0.m3u8?x=1';
      final label = RegExp(r'(\d{3,4})p?\.m3u8').firstMatch(url)?.group(1);
      expect(label, isNull);
    });

    test('a genuinely labelled variant is still picked up', () {
      const url = 'https://cdn.example.com/video/480.m3u8?x=1';
      final label = RegExp(r'(\d{3,4})p?\.m3u8').firstMatch(url)?.group(1);
      expect(label, '480');
    });
  });
}
