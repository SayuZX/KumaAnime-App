import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/aniskip/aniskip.dart';
import 'package:kumaanime/features/player/services/watch_playback_policy.dart';
import 'package:kumaanime/features/player/services/watch_progress.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';

VideoStream _stream(String server, String quality) => VideoStream(
  url: '$server/$quality',
  quality: quality,
  server: server,
  backup: false,
);

PlayerDataProvider _show() {
  final stream = _stream('A', '720p');
  final data = PlayerDataProvider(
    initialStreams: [stream],
    initialStream: stream,
    epLinks: [
      EpisodeDetails(episodeLink: 'first', episodeNumber: 7),
      EpisodeDetails(episodeLink: 'next', episodeNumber: 8),
    ],
    showTitle: 'Show',
    selectedSource: 'A',
    showId: 23,
    startIndex: 0,
    altDatabases: [],
    lastWatchDuration: null,
  );
  addTearDown(data.dispose);
  return data;
}

class _DelayedHistory extends WatchHistory {
  final pending = Completer<void>();
  final writes = <double>[];
  int? writesAtRead;

  @override
  Future<void> record(WatchHistoryEntry entry) async {
    writes.add(entry.fraction * 100);
    await pending.future;
  }

  @override
  Future<Map<int, double>> percentages(String key) async {
    writesAtRead = writes.length;
    return const {};
  }
}

void main() {
  test(
    'server identity outranks quality and file size does not affect quality',
    () {
      final previous = _stream('Main Server', '720p [20 MB]');
      final other = _stream('Other', '720p');
      final lower = _stream('main-server', '480p');
      final same = _stream('main server', '720p [15 MB]');
      expect(preferredEpisodeStream([other, lower, same], previous), same);
      expect(preferredEpisodeStream([other, lower], previous), lower);
      expect(preferredEpisodeStream([other], previous), other);
    },
  );

  test('automatic opening and ending skips have distinct end boundaries', () {
    int? skip(int position, int duration) => autoSkipSeconds(
      positionSeconds: position,
      durationMs: duration,
      opening: SkipInterval(start: 2, end: 5, epLength: 20, id: 'op'),
      ending: SkipInterval(start: 15, end: 19, epLength: 20, id: 'ed'),
    );
    expect(skip(1, 20000), isNull);
    expect(skip(5, 20000), 1);
    expect(skip(6, 20000), isNull);
    expect(skip(15, 19000), isNull);
    expect(skip(15, 19001), 4);
    expect(skip(19, 20000), isNull);
  });

  test(
    'resume respects source identity, explicit progress and completion',
    () async {
      final data = _show();
      final session = {
        'contentId': data.contentId,
        'contentKind': data.contentKind.name,
        'title': data.showTitle,
        'episodeIndex': 0,
        'selectedSource': 'B',
        'progress': .45,
        'quality': '1080p',
      };
      final progress = WatchProgress(history: _DelayedHistory());
      progress.restore(data, session);
      expect(await progress.resumePercentage(data, 0, enabled: true), 0);
      expect(data.preferredQuality, isNull);
      session['selectedSource'] = data.selectedSource;
      progress.restore(data, session);
      expect(data.preferredQuality, '1080p');
      expect(await progress.resumePercentage(data, 0, enabled: true), 45);
      expect(await progress.resumePercentage(data, 0, enabled: false), 0);
      data.lastWatchDuration = 90;
      progress.restore(data, session);
      expect(await progress.resumePercentage(data, 0, enabled: true), 0);
    },
  );

  test('switching episodes waits for local writes without duplicating paused progress', () async {
    final data = _show();
    final history = _DelayedHistory();
    final sessions = <Map<String, dynamic>>[];
    var cleared = false;
    final progress = WatchProgress(
      history: history,
      saveSession: (session) async => sessions.add(session),
      clearSession: () async {
        cleared = true;
      },
    );
    progress.save(data, 35000, 100000);
    progress.save(data, 35000, 100000);
    expect(sessions.single['progress'], .35);
    expect(sessions.single['episodeIndex'], 0);
    expect(sessions.single['episodeNumber'], 7);
    expect(progress.checkpointDue(0, 64999), isFalse);
    expect(progress.checkpointDue(0, 65000), isTrue);
    progress.save(data, 90000, 100000);
    expect(cleared, isTrue);
    final next = progress.resumePercentage(data, 1, enabled: true);
    await Future<void>.value();
    expect(history.writes, [35]);
    history.pending.complete();
    await next;
    expect(history.writesAtRead, 2);
    expect(history.writes, [35, 90]);
    expect(await progress.resumePercentage(data, 0, enabled: true), 0);
  });
}
