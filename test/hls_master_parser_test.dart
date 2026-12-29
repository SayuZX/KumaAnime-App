import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';

const _demuxedMaster = '''
#EXTM3U
#EXT-X-VERSION:4
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-group",NAME="Japanese",LANGUAGE="jpn",DEFAULT=YES,AUTOSELECT=YES,CHANNELS="2",URI="audio/jpn/index.m3u8"
#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="audio-group",NAME="English",LANGUAGE="eng",DEFAULT=NO,AUTOSELECT=YES,CHANNELS="2",URI="audio/eng/index.m3u8"
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720,CODECS="avc1.4d401f,mp4a.40.2",AUDIO="audio-group"
video/720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080,CODECS="avc1.640028,mp4a.40.2",AUDIO="audio-group"
video/1080/index.m3u8
''';

const _muxedMaster = '''
#EXTM3U
#EXT-X-VERSION:3
#EXT-X-STREAM-INF:BANDWIDTH=2500000,RESOLUTION=1280x720
video/720/index.m3u8
#EXT-X-STREAM-INF:BANDWIDTH=5000000,RESOLUTION=1920x1080
video/1080/index.m3u8
''';

void main() {
  group('parseHlsMasterContent - demuxed (separate audio renditions)', () {
    late ParsedHlsMaster master;

    setUp(() {
      master = parseHlsMasterContent(
        _demuxedMaster,
        'https://cdn.example.com/anime/ep1/master.m3u8',
      );
    });

    test('detects every audio rendition', () {
      expect(master.audioStreams.length, 2);
      expect(master.audioStreams.map((a) => a.language), ['jpn', 'eng']);
    });

    test('resolves relative audio URIs against the playlist base', () {
      expect(
        master.audioStreams.first.url,
        'https://cdn.example.com/anime/ep1/audio/jpn/index.m3u8',
      );
    });

    test('parses URI values that contain "=" without truncating them', () {
      final withQuery = parseHlsMasterContent(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Japanese",LANGUAGE="jpn",CHANNELS="2",URI="audio.m3u8?token=abc123&exp=999"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1280x720,AUDIO="a"\n'
        'v.m3u8\n',
        'https://cdn.example.com/x/master.m3u8',
      );
      expect(
        withQuery.audioStreams.single.url,
        'https://cdn.example.com/x/audio.m3u8?token=abc123&exp=999',
      );
    });

    test('keeps renditions that omit optional attributes', () {
      final sparse = parseHlsMasterContent(
        '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="Audio",URI="audio.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=1280x720,AUDIO="a"\n'
        'v.m3u8\n',
        'https://cdn.example.com/x/master.m3u8',
      );
      expect(sparse.audioStreams.length, 1);
      expect(sparse.audioStreams.single.language, isNotEmpty);
    });

    test('marks variants as needing an external audio rendition', () {
      expect(master.qualityStreams.every((q) => q.audioGroup == 'audio-group'),
          isTrue);
      expect(master.hasSeparateAudio, isTrue);
      expect(master.audioForGroup('audio-group')?.language, 'jpn');
    });
  });

  group('parseHlsMasterContent - muxed (audio inside variants)', () {
    test('reports no separate audio renditions', () {
      final master = parseHlsMasterContent(
        _muxedMaster,
        'https://cdn.example.com/anime/ep1/master.m3u8',
      );
      expect(master.audioStreams, isEmpty);
      expect(master.hasSeparateAudio, isFalse);
      expect(master.qualityStreams.length, 2);
    });
  });

  group('parseHlsMasterContent - malformed input', () {
    test('does not drop the last variant when the URI line is final', () {
      final master = parseHlsMasterContent(
        '#EXTM3U\n#EXT-X-STREAM-INF:BANDWIDTH=1,RESOLUTION=640x360\nv.m3u8',
        'https://cdn.example.com/x/master.m3u8',
      );
      expect(master.qualityStreams.length, 1);
    });

    test('tolerates CRLF line endings', () {
      final master = parseHlsMasterContent(
        _demuxedMaster.replaceAll('\n', '\r\n'),
        'https://cdn.example.com/anime/ep1/master.m3u8',
      );
      expect(master.audioStreams.length, 2);
      expect(master.audioStreams.first.url, isNot(contains('\r')));
    });
  });
}
