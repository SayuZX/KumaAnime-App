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
  @override
  bool supportsBackgroundPlayback = false;

  final updates = StreamController<Map>.broadcast(sync: true);
  final commands = <(String, Object?)>[];
  final _connections = <int, Completer<MusicTransport?>>{};
  bool unavailable = false;

  @override
  Future<MusicTransport?> connect(int request, String videoId) => unavailable
      ? Future.value()
      : (_connections[request] = Completer<MusicTransport?>()).future;

  @override
  Stream<Map> get events => updates.stream;

  @override
  Future<void> send(String command, [Object? argument]) async {
    commands.add((command, argument));
    if (command == 'releaseFocus') {
      _connections.remove((argument as Map)['request'])?.complete(null);
    }
  }

  @override
  void dispose() {
    for (final pending in _connections.values) {
      pending.complete(null);
    }
    _connections.clear();
    unawaited(updates.close());
  }
}

/// Tests deliver decoder callbacks independently of the recorded commands.
class TestTransport
    implements MusicTransport, MusicRatePlayback, MusicGainPlayback {
  final calls = <String>[];
  Completer<void>? closing;

  static TestTransport attach(MusicController music) {
    final frame = TestTransport();
    expect(music.attachTransport(music.playbackRequest, frame), isTrue);
    music.transportReady(frame);
    return frame;
  }

  static TestTransport playing(MusicController music, {int position = 0}) {
    final frame = attach(music);
    music.transportUpdate(frame, 1, position, music.current!.seconds * 1000);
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
