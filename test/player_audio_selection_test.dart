import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/extractQuality.dart';
import 'package:kumaanime/core/database/aniskip/aniskip.dart';
import 'package:kumaanime/ui/models/playerControllers/videoController.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';
import 'package:kumaanime/ui/models/providers/playerProvider.dart';

AudioStream track(String id, String name, {String group = 'main'}) =>
    AudioStream(
      backendId: id,
      groupId: group,
      name: name,
      url: '',
      language: 'en',
      channels: '2',
    );

PlayerDataProvider data() {
  final stream = VideoStream(
      quality: '720p',
      url: 'https://example.test/master.m3u8',
      server: 'test',
      backup: false);
  return PlayerDataProvider(
    initialStreams: [stream],
    initialStream: stream,
    epLinks: [],
    showTitle: 'Audio selection',
    selectedSource: 'test',
    showId: 1,
    startIndex: 0,
    altDatabases: [],
    lastWatchDuration: null,
  );
}

class Backend extends Fake implements VideoController {
  Backend(this.tracks) : selectedAudioTrack = tracks.first;

  List<AudioStream> tracks;
  List<AudioStream>? nextTracks;
  Completer<void>? selection;
  Completer<void>? qualityChange;
  bool rejectSelection = false;

  @override
  int? duration;
  @override
  int? position;
  Duration? seekTarget;

  @override
  Future<void> seekTo(Duration duration) async {
    seekTarget = duration;
  }

  @override
  AudioStream? selectedAudioTrack;

  @override
  Future<List<AudioStream>> getAudioTracks() async => tracks;

  @override
  Future<void> setAudioTrack(AudioStream requested) async {
    final available =
        tracks.where((item) => item.backendId == requested.backendId);
    if (available.length != 1) throw StateError('Track not available');
    if (selection != null) await selection!.future;
    if (rejectSelection) throw StateError('Backend rejected audio track');
    selectedAudioTrack = available.single;
  }

  @override
  Future<void> setQuality(QualityStream quality) async {
    if (qualityChange != null) await qualityChange!.future;
    if (nextTracks != null) {
      tracks = nextTracks!;
      selectedAudioTrack = tracks.first;
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final quality = QualityStream(
      url: 'https://example.test/1080.m3u8',
      quality: '1080p',
      resolution: '1920x1080');

  test('same-language choice changes UI only after backend acknowledgement',
      () async {
    final main = track('1', 'Main');
    final commentary = track('2', 'Commentary');
    final backend = Backend([main, commentary])..selection = Completer<void>();
    final dp = data();
    final pp = PlayerProvider(backend, false);
    await pp.refreshAudioTracks(dp);

    final change = pp.setAudioTrack(commentary, dataProvider: dp);
    expect(dp.state.currentAudioTrack.backendId, '1');
    backend.selection!.complete();
    await change;
    expect(dp.state.currentAudioTrack.backendId, '2');

    backend.rejectSelection = true;
    await expectLater(
        pp.setAudioTrack(main, dataProvider: dp), throwsStateError);
    expect(dp.state.currentAudioTrack.backendId, '2');
    expect(backend.selectedAudioTrack?.backendId, '2');
    await expectLater(
        pp.setAudioTrack(track('missing', 'Main'), dataProvider: dp),
        throwsStateError);
    expect(dp.state.currentAudioTrack.backendId, '2');
    pp.dispose();
    dp.dispose();
  });

  test(
      'quality reload restores commentary rather than the first same-language track',
      () async {
    final backend = Backend(
        [track('old-main', 'Main'), track('old-commentary', 'Commentary')]);
    final dp = data();
    final pp = PlayerProvider(backend, false);
    await pp.setAudioTrack(backend.tracks.last, dataProvider: dp);
    backend.nextTracks = [
      track('new-main', 'Main'),
      track('new-commentary', 'Commentary')
    ];

    dp.update(dp.state.copyWith(qualities: [quality]));
    await pp.setQuality(quality, dataProvider: dp);
    expect(dp.state.currentAudioTrack.backendId, 'new-commentary');
    expect(backend.selectedAudioTrack?.backendId, 'new-commentary');
    pp.dispose();
    dp.dispose();
  });

  test(
      'ambiguous renditions after reload report the actual default instead of guessing',
      () async {
    final backend = Backend([track('old', 'Commentary')]);
    final dp = data();
    final pp = PlayerProvider(backend, false);
    await pp.refreshAudioTracks(dp);
    backend.nextTracks = [
      track('main', 'Main'),
      track('commentary-a', 'Commentary'),
      track('commentary-b', 'Commentary')
    ];

    dp.update(dp.state.copyWith(qualities: [quality]));
    await pp.setQuality(quality, dataProvider: dp);
    expect(dp.state.currentAudioTrack.backendId, 'main');
    pp.dispose();
    dp.dispose();
  });

  test('episode change clears preloaded servers, skip intervals and slider together', () {
    final dp = data();
    addTearDown(dp.dispose);
    final stream = dp.state.currentStream;
    final next = VideoStream(quality: '720p', url: 'https://example.test/ep2.mp4',
        server: 'second', backup: false);
    final opening = SkipInterval(start: 5, end: 91, epLength: 1200, id: 'op');
    dp.update(dp.state.copyWith(
      preloadStarted: true, preloadedSources: [next], opSkip: opening,
      sliderValue: 451, currentTimeStamp: '07:31', maxTimeStamp: '20:00',
      qualities: [quality], currentQuality: quality,
    ));
    dp.selectSource(0, [stream], stream);
    expect(dp.state.preloadedSources.single, same(next));
    expect(dp.state.opSkip, isNull);
    dp.update(dp.state.copyWith(opSkip: opening, edSkip: opening, sliderValue: 225));
    dp.selectSource(1, [next], next);
    expect(dp.state.currentStream, same(next));
    expect(dp.state.currentEpIndex, 1);
    expect(dp.state.preloadStarted, isFalse);
    expect(dp.state.preloadedSources, isEmpty);
    expect(dp.state.sliderValue, 0);
    expect(dp.state.opSkip, isNull);
    expect(dp.state.edSkip, isNull);
    expect(dp.state.qualities, isEmpty);
  });

  test('cancelling auto-next survives a server retry but not another episode', () {
    final pp = PlayerProvider(Backend([track('main', 'Main')]), false);
    addTearDown(pp.dispose);
    pp.cancelAutoNext();
    pp.failPlayback();
    pp.toggleControlsVisibility(action: false);
    expect(pp.state.controlsVisible, isTrue);
    pp.beginLoad(newEpisode: false);
    expect(pp.playbackFailed, isFalse);
    expect(pp.autoNextCancelled, isTrue);
    pp.beginLoad(newEpisode: true);
    expect(pp.autoNextCancelled, isFalse);
  });

  test('jumping near the boundaries never seeks negative or triggers completion', () async {
    final backend = Backend([track('main', 'Main')]);
    final pp = PlayerProvider(backend, false);
    addTearDown(pp.dispose);
    await pp.fastForward(10);
    expect(backend.seekTarget, isNull);
    backend.duration = 300;
    backend.position = 250;
    await pp.fastForward(10);
    expect(backend.seekTarget!.inMilliseconds, inInclusiveRange(250, 299));
    await pp.fastForward(-10);
    expect(backend.seekTarget, Duration.zero);
    backend.duration = 120000;
    backend.position = 25760;
    await pp.fastForward(10);
    expect(backend.seekTarget, const Duration(milliseconds: 35760));
  });

  test('late quality acknowledgement cannot overwrite a new episode', () async {
    final backend = Backend([track('old', 'Main')])..qualityChange = Completer<void>();
    final dp = data();
    final pp = PlayerProvider(backend, false);
    addTearDown(dp.dispose);
    addTearDown(pp.dispose);
    dp.update(dp.state.copyWith(qualities: [quality]));
    final change = pp.setQuality(quality, dataProvider: dp);
    final next = VideoStream(quality: '480p', url: 'https://example.test/next.mp4',
        server: 'other', backup: false);
    dp.selectSource(1, [next], next);
    backend.qualityChange!.complete();
    await change;
    expect(dp.state.currentStream, same(next));
    expect(dp.state.currentQuality.url, isNot(quality.url));
    expect(dp.state.audioTracks, isEmpty);
    expect(dp.preferredQuality, isNull);
  });

  test('failed quality change leaves the accepted quality selected', () async {
    final backend = Backend([track('main', 'Main')])..qualityChange = Completer<void>();
    final dp = data();
    final pp = PlayerProvider(backend, false);
    addTearDown(dp.dispose);
    addTearDown(pp.dispose);
    final initial = QualityStream(url: 'https://example.test/720.m3u8',
        quality: '720p', resolution: '1280x720');
    dp.update(dp.state.copyWith(qualities: [initial, quality], currentQuality: initial));
    final change = pp.setQuality(quality, dataProvider: dp);
    final rejected = expectLater(change, throwsStateError);
    backend.qualityChange!.completeError(StateError('Variant unavailable'));
    await rejected;
    expect(dp.state.currentQuality, same(initial));
    expect(dp.preferredQuality, isNull);
  });

  test(
      'a completed selection from an old source never becomes the new source selection',
      () async {
    final backend =
        Backend([track('main', 'Main'), track('other', 'Commentary')])
          ..selection = Completer<void>();
    final dp = data();
    final pp = PlayerProvider(backend, false);
    await pp.refreshAudioTracks(dp);
    final change = pp.setAudioTrack(backend.tracks.last, dataProvider: dp);
    final next = VideoStream(
        quality: '720p',
        url: 'https://example.test/next.mp4',
        server: 'next',
        backup: false);
    dp.selectSource(1, [next], next);
    backend.selection!.complete();
    await change;
    expect(dp.state.audioTracks, isEmpty);
    expect(dp.state.currentAudioTrack.backendId, isNull);
    pp.dispose();
    dp.dispose();
  });
}
