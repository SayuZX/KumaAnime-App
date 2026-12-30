import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kumaanime/core/music/music.dart';

MusicTrack testVideo(
  String id, {
  String? title,
  String artist = 'Studio',
  int seconds = 210,
}) => MusicTrack.youtube(
  videoId: id,
  title: title ?? 'Video $id',
  artist: artist,
  seconds: seconds,
)!;

List<MusicTrack> soundtracks() => [
  for (final letter in ['A', 'B'])
    testVideo('soundtrack$letter', title: 'Soundtrack $letter', seconds: 192),
];

/// Exercises the real catalog/cache. Playback enrichment is deterministic and
/// independent of the catalog requests under test.
class FixtureRepository extends MusicRepository {
  FixtureRepository({YouTubeDataApiClient? dataApi, this.cues = const []})
    : super(
        dataApi:
            dataApi ??
            YouTubeDataApiClient(
              apiKey: '',
              client: MockClient(
                (_) async => fail('Unexpected catalog request'),
              ),
            ),
        lyricsService: LyricsService(
          client: MockClient((_) async => http.Response('', 404)),
        ),
      );

  final List<LyricsLine> cues;

  @override
  Future<LyricsData?> fetchLyrics(
    MusicTrack track, {
    bool forceRefresh = false,
  }) async => cues.isEmpty
      ? null
      : LyricsData(trackId: track.id, source: 'Test', syncedLines: cues);

  @override
  Future<List<MusicTrack>> fetchRelatedSongs(
    MusicTrack track, {
    bool refresh = false,
  }) async => const [];
}

class FocusBridge implements MusicPlayback {
  final updates = StreamController<Map>.broadcast(sync: true);
  final commands = <(String, Object?)>[];

  @override
  Stream<Map> get events => updates.stream;

  @override
  Future<void> send(String command, [Object? argument]) async {
    commands.add((command, argument));
  }

  @override
  void dispose() => updates.close();
}

/// A play request alone does not confirm playback. Tests deliver the iframe's
/// ready and state-change callbacks independently of the recorded commands.
class TestFrame implements YouTubePlayback, MusicRatePlayback {
  final calls = <String>[];
  Completer<void>? closing;

  static TestFrame attach(MusicController music) {
    final frame = TestFrame();
    expect(music.attachVideo(music.videoRequest, frame), isTrue);
    music.videoReady(frame);
    return frame;
  }

  static TestFrame playing(MusicController music, {int position = 0}) {
    final frame = attach(music);
    music.videoUpdate(frame, 1, position, music.current!.seconds * 1000);
    return frame;
  }

  @override
  Future<void> close() async {
    calls.add('close');
    await closing?.future;
  }

  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> play() async => calls.add('play');
  @override
  Future<void> seek(int milliseconds) async => calls.add('seek:$milliseconds');
  @override
  Future<void> setVolume(double volume) async => calls.add('volume:$volume');
  @override
  Future<void> setRate(double rate) async => calls.add('speed:$rate');
}
