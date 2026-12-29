import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/controllers/subtitle_controller.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/models/subtitle.dart';
import 'package:kumaanime/services/subtitle_repository.dart';
import 'package:kumaanime/services/subtitle_service.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';

class _Tracks implements SubtitleRepository {
  final requests = <int, Completer<List<SubtitleTrack>>>{};
  @override
  Future<List<SubtitleTrack>> fetchSubtitleTracks(
    int animeId,
    int episodeNumber, {
    String? title,
    List<String> altTitles = const [],
    ContentKind contentKind = ContentKind.anime,
  }) {
    final request = Completer<List<SubtitleTrack>>();
    requests[episodeNumber] = request;
    return request.future;
  }
}

class _Parser extends Fake implements SubtitleService {
  final calls = <String>[];
  final slow = Completer<List<Subtitle>>();
  @override
  Future<List<Subtitle>> loadAndParseSubtitle(
    SubtitleTrack track, {
    Map<String, String>? headers,
  }) async {
    calls.add(track.url);
    if (track.url == 'broken') throw const FormatException();
    if (track.url == 'slow') return slow.future;
    return [
      Subtitle(
        dialogue: track.url,
        start: Duration.zero,
        end: const Duration(seconds: 2),
      ),
    ];
  }
}

void main() {
  late _Tracks repo;
  late _Parser parser;
  late SubtitleController controller;
  setUp(() {
    repo = _Tracks();
    parser = _Parser();
    controller = SubtitleController(repository: repo, service: parser);
  });
  const first = SubtitleTrack(
    language: 'English',
    url: 'broken',
    format: 'ass',
  );
  const second = SubtitleTrack(
    language: 'Indonesia',
    url: 'next',
    format: 'vtt',
  );
  const slow = SubtitleTrack(language: 'English', url: 'slow', format: 'srt');

  test('a delayed episode cannot overwrite the selected episode or start another download', () async {
    final previous = controller.loadSubtitlesForEpisode(1, 1, 'English');
    final next = controller.loadSubtitlesForEpisode(1, 2, 'English');
    repo.requests[2]!.complete(const [first, first, second]);
    await next;
    repo.requests[1]!.complete(const [first]);
    await previous;
    expect(parser.calls, ['broken', 'next']);
    expect(controller.parsedSubtitles.single.dialogue, 'next');
    expect(controller.selectedTrack, second);
    expect(controller.isLoading, isFalse);
  });

  test('turning subtitles off while parsing keeps them off', () async {
    final loading = controller.changeTrack(slow);
    await controller.changeTrack(null);
    parser.slow.complete([
      Subtitle(
        dialogue: 'stale',
        start: Duration.zero,
        end: const Duration(seconds: 1),
      ),
    ]);
    await loading;
    expect(controller.parsedSubtitles, isEmpty);
    expect(controller.selectedTrack, isNull);
    expect(controller.isLoading, isFalse);
  });

  test('stream subtitle still works if external catalog fails; disposal cancels further work', () async {
    final loading = controller.loadSubtitlesForEpisode(
      1,
      2,
      'English',
      streamSubtitleUrl: 'stream',
      streamSubtitleFormat: 'ass',
    );
    repo.requests[2]!.completeError(TimeoutException('offline'));
    await loading;
    expect(controller.selectedTrack?.format, 'ass');
    expect(controller.parsedSubtitles.single.dialogue, 'stream');
    final next = controller.loadSubtitlesForEpisode(1, 3, 'English');
    controller.dispose();
    repo.requests[3]!.complete(const [first, second]);
    await next;
    expect(parser.calls, ['stream']);
  });
}
