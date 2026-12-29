import 'dart:async';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/data/resumeSession.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/data/subIndoWatched.dart';
import 'package:kumaanime/ui/models/providers/playerDataProvider.dart';

/// One watch route. History stores one-based percentages; sessions use a
/// zero-based episode index and a fraction of the video's duration.
class WatchProgress {
  WatchProgress({
    WatchHistory? history,
    this.saveSession = ResumeSession.save,
    this.clearSession = ResumeSession.clear,
  }) : _history = history ?? WatchHistory.instance;

  final WatchHistory _history;
  final Future<void> Function(Map<String, dynamic>) saveSession;
  final Future<void> Function() clearSession;

  static const _checkpointMs = 30000;
  static const _completed = WatchHistoryEntry.completedFraction;
  int? _lastMarked;
  final _percentages = <int, double>{};
  Future<void> _pendingWrite = Future.value();
  List<Map<String, dynamic>>? _episodeMaps;
  (int, int, String, String)? _lastSaved;

  void restore(PlayerDataProvider data, Map<String, dynamic>? session) {
    final index = data.state.currentEpIndex;
    final initial = data.lastWatchDuration;
    if (initial != null) _percentages[index] = initial;
    if (session == null ||
        session['contentId'] != data.contentId ||
        session['contentKind'] != data.contentKind.name ||
        session['episodeIndex'] != index ||
        session['selectedSource'] != data.selectedSource ||
        session['title'] != data.showTitle) {
      return;
    }
    final quality = session['quality'];
    if (quality is String) data.preferredQuality = quality;
    final progress = session['progress'];
    if (progress is num) _percentages[index] ??= progress.toDouble() * 100;
  }

  String? _historyKey(PlayerDataProvider data) {
    if (data.showId > 0) return WatchHistory.catalogKey(data.showId);
    if (!SubIndoWatched.isAnime(data.contentId)) return null;
    return WatchHistory.sourceKey(data.contentId);
  }

  Future<double> resumePercentage(
    PlayerDataProvider data,
    int index, {
    required bool enabled,
  }) async {
    if (!enabled) return 0;
    var percentage = _percentages[index];
    final key = _historyKey(data);
    if (percentage == null && key != null) {
      try {
        await _pendingWrite;
        final saved = await _history.percentages(key);
        for (final entry in saved.entries) {
          _percentages.putIfAbsent(entry.key - 1, () => entry.value);
        }
        percentage = _percentages[index];
      } catch (error) {
        Logs.player.log('[PLAYER] Failed to read progress: $error');
      }
    }
    return percentage != null && percentage > 0 && percentage < _completed * 100
        ? percentage
        : 0;
  }

  bool checkpointDue(int index, int positionMs) {
    if (positionMs < _checkpointMs) return false;
    final last = _lastSaved;
    return last == null ||
        last.$1 != index ||
        (positionMs - last.$2).abs() >= _checkpointMs;
  }

  void save(PlayerDataProvider data, int positionMs, int durationMs) {
    if (positionMs <= 0 || durationMs <= 0) return;
    final state = data.state;
    final index = state.currentEpIndex;
    final episode = data.epLinks.elementAtOrNull(index);
    if (episode == null) return;
    final snapshot = (
      index,
      positionMs,
      state.currentStream.url,
      state.currentQuality.url,
    );
    if (_lastSaved == snapshot) return;
    _lastSaved = snapshot;

    final progress = positionMs / durationMs;
    final percentage = progress * 100;
    _percentages[index] = percentage;
    data.lastWatchDuration = percentage;
    if (_historyKey(data) != null) {
      final source = data.showId <= 0 ? data.contentId : null;
      final entry = WatchHistoryEntry(
        id: data.showId,
        title: data.showTitle,
        coverImage: data.coverImageUrl ?? '',
        sourceKey: source,
        sourceId: data.selectedSource,
        totalEpisodes: data.totalEpisodes,
        rating: data.rating,
        watched: progress >= WatchHistoryEntry.watchedFraction
            ? index + 1
            : index,
        episode: index + 1,
        fraction: progress.clamp(0.0, 1.0),
      );
      final mark = source != null && _lastMarked != index;
      _lastMarked = index;
      _pendingWrite = _pendingWrite
          .then((_) async {
            if (mark) await SubIndoWatched.mark(source, episode.episodeNumber);
            await _history.record(entry);
          })
          .catchError((Object error) {
            Logs.player.log('[PLAYER] Failed to save episode progress: $error');
          });
    }

    final write = progress >= _completed
        ? clearSession()
        : saveSession({
            'showId': data.showId,
            if (data.totalEpisodes != null) 'totalEpisodes': data.totalEpisodes,
            if (data.rating != null) 'rating': data.rating,
            'contentId': data.contentId,
            'contentKind': data.contentKind.name,
            'title': data.showTitle,
            'cover': data.coverImageUrl,
            'episodeIndex': index,
            'episodeNumber': episode.episodeNumber,
            'progress': progress,
            'positionMs': positionMs,
            'durationMs': durationMs,
            'stream': state.currentStream.toMap(),
            'quality': data.preferredQuality ?? state.currentQuality.quality,
            'epLinks': _episodeMaps ??= data.epLinks
                .map((e) => e.toMap())
                .toList(growable: false),
            'selectedSource': data.selectedSource,
            'preferDubs': data.preferDubs,
          });
    unawaited(
      write.catchError((Object error) {
        Logs.player.log('[PLAYER] Failed to save resume session: $error');
      }),
    );
  }
}
