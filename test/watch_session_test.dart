import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/core/services/watchSessionTracker.dart';

void main() {
  group('WatchSessionTracker logic', () {
    test('skipping to end does not accumulate valid watch time', () {
      final tracker = WatchSessionTracker(
        contentId: '100',
        contentKind: 'anime',
        episodeIndex: 0,
        totalDurationMs: 1200000, // 20 minutes
      );

      // User starts at 0
      tracker.onProgressUpdate(positionMs: 0, isPlaying: true, speed: 1.0);
      // Fast forward directly to 1,195,000 ms in 2 seconds
      tracker.onProgressUpdate(
        positionMs: 1195000,
        isPlaying: true,
        speed: 1.0,
        now: DateTime.now().add(const Duration(seconds: 2)),
      );

      expect(tracker.isLocallyEligible(threshold: 0.85), isFalse);
      expect(tracker.localPlayedMs, lessThan(10000));
    });

    test('continuous playback accumulates watched time', () {
      final tracker = WatchSessionTracker(
        contentId: '100',
        contentKind: 'anime',
        episodeIndex: 0,
        totalDurationMs: 100000, // 100 seconds
      );

      var time = DateTime.now();
      tracker.onProgressUpdate(positionMs: 0, isPlaying: true, speed: 1.0, now: time);

      // Watch 90 seconds in 10s increments
      for (int i = 1; i <= 9; i++) {
        time = time.add(const Duration(seconds: 10));
        tracker.onProgressUpdate(
          positionMs: i * 10000,
          isPlaying: true,
          speed: 1.0,
          now: time,
        );
      }

      expect(tracker.localPlayedMs, greaterThanOrEqualTo(85000));
      expect(tracker.isLocallyEligible(threshold: 0.85), isTrue);
    });

    test('paused video does not add watched time', () {
      final tracker = WatchSessionTracker(
        contentId: '100',
        contentKind: 'anime',
        episodeIndex: 0,
        totalDurationMs: 100000,
      );

      var time = DateTime.now();
      tracker.onProgressUpdate(positionMs: 10000, isPlaying: true, speed: 1.0, now: time);
      // Pause for 30 seconds
      time = time.add(const Duration(seconds: 30));
      tracker.onProgressUpdate(positionMs: 10000, isPlaying: false, speed: 1.0, now: time);

      expect(tracker.localPlayedMs, lessThanOrEqualTo(10000));
    });

    test('seeking backward does not credit time', () {
      final tracker = WatchSessionTracker(
        contentId: '100',
        contentKind: 'anime',
        episodeIndex: 0,
        totalDurationMs: 100000,
      );

      var time = DateTime.now();
      tracker.onProgressUpdate(positionMs: 50000, isPlaying: true, speed: 1.0, now: time);
      // Rewind to 10s
      time = time.add(const Duration(seconds: 2));
      tracker.onProgressUpdate(positionMs: 10000, isPlaying: true, speed: 1.0, now: time);

      expect(tracker.lastPositionMs, 10000);
    });
  });
}
