import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/content/content.dart';
import 'package:kumaanime/features/content/playback/captions.dart';
import 'package:kumaanime/features/content/playback/policy.dart';
import 'package:kumaanime/features/player/models/player_models.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';
import 'package:media_kit/media_kit.dart' show AudioTrack, VideoTrack;

void main() {
  ContentSource stream(
    String path, {
    String format = 'mp4',
    int height = 0,
    ContentData extras = const {},
  }) => ContentSource.fromMap({
    'url': 'https://media.example.org/$path',
    'format': format,
    'provider': 'example',
    'license': 'Public domain',
    'height': height,
    ...extras,
  });

  test('remote media cannot reference local paths, credentials, private hosts or unsafe protocols', () {
    for (final url in [
      'file:///tmp/clip.webm',
      'http://media.example.org/video',
      'https://name:password@media.example.org/video',
      'https://media.example.org:80/film',
      'https://localhost/source',
      'https://127.0.0.1/film',
      'https://[::1]/film',
      'https://media.example.org/video%0d%0aheader',
      'https://media.example.org/v%FF',
      'https://media.example.org/v#fragment',
      'https://media.internal/v',
      'https://media.example.org\\@other.example.org',
      'rtsp://media.example.org/video',
    ]) {
      expect(mediaUri(url, offline: false), isNull, reason: url);
    }
    const authorized = 'https://media.example.org/film%202.webm?auth=a%2Fb%3D';
    expect(mediaUri(authorized, offline: false).toString(), authorized);
  });

  test(
    'offline permission and protocol cannot be borrowed from remote streams',
    () {
      final path = Uri.file('/data/downloads/episode 1.webm').toString();
      expect(mediaUri(path, offline: true), isNotNull);
      for (final bad in [
        'file://host/private',
        'file:///downloads/../private',
        'file:///downloads/%2E%2E/private',
        'file:////network/share',
        'file:///tmp/v?remote=1',
        'https://media.example.org/v',
      ]) {
        expect(mediaUri(bad, offline: true), isNull, reason: bad);
      }
      expect(
        sourceRejection(stream('local', extras: {'url': path}), offline: true),
        'rights',
      );
      expect(
        sourceRejection(
          stream(
            'local',
            extras: {'url': path, 'downloadable': true, 'offlineExpiresAt': 1},
          ),
          offline: true,
        ),
        'expired',
      );
      expect(
        sourceRejection(
          stream(
            'local',
            format: 'webm',
            extras: {'url': path, 'downloadable': true},
          ),
          offline: true,
        ),
        isNull,
      );
    },
  );

  test('selection filters expired, unlicensed and encrypted media before honoring quality or manual choice', () {
    final high = stream('high', height: 1080),
        medium = stream('medium', height: 720),
        low = stream('low', height: 480),
        master = stream('master', format: 'hls'),
        manifest = stream('manifest', format: 'dash');
    final invalid = [
      stream('expired', extras: {'expiresAt': '2000-01-01T00:00:00Z'}),
      stream('broken', extras: {'expiresAt': 'unknown'}),
      stream('private', extras: {'license': ''}),
      stream('blocked', extras: {'drm': 'widevine'}),
      stream('blocked2', extras: {'encrypted': true}),
      stream('page', format: 'html'),
    ];
    final choices = [high, medium, low, master, manifest, low, ...invalid];
    expect(
      orderSources(
        choices,
        offline: false,
        preferredHeight: 720,
        selected: invalid.first.url,
      ),
      [master, manifest, medium, low, high],
    );
    expect(
      orderSources(
        choices,
        offline: false,
        preferredHeight: 720,
        selected: low.url,
      ),
      [low, master, manifest, medium, high],
    );
    expect(choices.first, high);
  });

  test('caption matching prefers selected language then Indonesian, regardless of embedded tag spelling', () {
    const off = NovaSubtitleTrack(id: 'off', label: 'Off', isOff: true),
        en = NovaSubtitleTrack(id: '2', label: 'English', language: 'eng'),
        id = NovaSubtitleTrack(
          id: '3',
          label: 'Bahasa Indonesia',
          language: 'id-ID',
        ),
        ja = NovaSubtitleTrack(id: '4', label: 'Japanese', language: 'jpn');
    expect(preferredSubtitle([off, en, id, ja], 'Indonesia'), id);
    expect(preferredSubtitle([off, en, id, ja], 'Jepang'), ja);
    expect(preferredSubtitle([off, en, id, ja], 'ko'), id);
    expect(preferredSubtitle([off], 'id'), isNull);
    expect(languageCode('ind'), 'id');
  });

  test(
    'audio recovery does not substitute the first track in the same language',
    () {
      const chosen = AudioTrack('1', 'Commentary', 'eng');
      const main = AudioTrack('1', 'Main', 'en');
      const commentary = AudioTrack('2', 'Commentary', 'en');
      expect(matchingAudioTrack(chosen, [main, commentary]), same(commentary));
      expect(matchingAudioTrack(chosen, [main]), isNull);
      expect(
        matchingAudioTrack(const AudioTrack('2', null, 'eng'), [
          main,
          commentary,
        ]),
        isNull,
      );
      expect(matchingAudioTrack(AudioTrack.auto(), [main, commentary]), isNull);
    },
  );

  test('overlapping captions survive backward seeks and disappear exactly at cue end', () {
    Subtitle line(int start, int end, String text) => Subtitle(
      start: Duration(seconds: start),
      end: Duration(seconds: end),
      dialogue: text,
    );
    final long = line(1, 10, 'A'),
        short = line(3, 5, 'B'),
        next = line(5, 7, 'C');
    final index = CaptionIndex([next, long, short]);
    expect(index.at(const Duration(seconds: 5)), [long, next]);
    expect(index.at(const Duration(seconds: 11)), isEmpty);
    expect(index.at(const Duration(seconds: 4)), [long, short]);
    expect(index.at(const Duration(seconds: 7)), [long]);
    expect(index.at(Duration.zero), isEmpty);
  });

  test(
    'invalid skip metadata and stale resume offsets never jump past the end',
    () {
      const length = Duration(seconds: 60);
      SkipInterval? segment(num start, num end) => SkipInterval.parse(
        {'start': start, 'end': end},
        length,
        NovaSkipKind.intro,
        'Intro',
      );
      expect(segment(-1, 2), isNull);
      expect(segment(10, 10), isNull);
      expect(segment(10, 63), isNull);
      expect(segment(double.nan, 5), isNull);
      final good = segment(4.25, 9)!;
      expect(good.contains(const Duration(milliseconds: 4250)), isTrue);
      expect(good.contains(const Duration(seconds: 9)), isFalse);
      expect(resumePosition(40000, length, completed: true), Duration.zero);
      expect(resumePosition(90000, length, completed: false), Duration.zero);
      expect(
        resumePosition(40125, length, completed: false),
        const Duration(milliseconds: 40125),
      );
    },
  );

  test('adaptive selection steps down on stalls but requires sustained buffer to step up', () {
    final ladder = AdaptiveQuality()
      ..reset([
        VideoTrack.auto(),
        const VideoTrack('a', null, null, h: 1080),
        const VideoTrack('b', null, null, h: 360),
        const VideoTrack('c', null, null, h: 720),
      ], preferredHeight: 720);
    VideoTrack? sample(int time, {bool stall = false}) => ladder.sample(
      now: Duration(seconds: time),
      ahead: Duration(seconds: stall ? 0 : 20),
      stalled: stall,
    );
    expect(ladder.current?.id, 'c');
    expect(sample(1, stall: true)?.id, 'b');
    expect(sample(10), isNull);
    expect(sample(20), isNull);
    expect(sample(21, stall: true), isNull);
    expect(sample(30), isNull);
    expect(sample(51)?.id, 'c');
    expect(sample(52, stall: true), isNull);
    expect(sample(60, stall: true)?.id, 'b');
  });
}
