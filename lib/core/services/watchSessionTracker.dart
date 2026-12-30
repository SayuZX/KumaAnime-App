import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/monetization/deviceSignals.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/services/watchQuotaService.dart';

enum WatchSessionStart {
  started,
  quotaExhausted,
  deviceQuotaExhausted,
  earlyAccessRequired,
  standingRestricted,
  standingUnavailable,
  unavailable,
  failed,
}

class WatchSessionReward {
  final bool awarded;
  final int xpAwarded;
  final int orbsAwarded;
  final int? balance;
  final String? reason;

  const WatchSessionReward({
    required this.awarded,
    this.xpAwarded = 0,
    this.orbsAwarded = 0,
    this.balance,
    this.reason,
  });
}

class WatchSessionTracker {
  final String contentId;
  final String contentKind;
  final int episodeIndex;
  final int totalDurationMs;
  final void Function(WatchSessionStart)? onStandingDenied;

  static const Duration _heartbeatInterval = Duration(seconds: 30);
  static const double _driftFactor = 1.25;
  static const int _graceMs = 1500;

  String? sessionId;
  int _localPlayedMs = 0;
  int _lastPositionMs = 0;
  DateTime _lastProgressAt;
  DateTime _lastHeartbeatSentAt;
  bool _completed = false;
  bool _disposed = false;
  bool _heartbeatInFlight = false;

  WatchSessionTracker({
    required this.contentId,
    required this.contentKind,
    required this.episodeIndex,
    required this.totalDurationMs,
    this.onStandingDenied,
    DateTime? startTime,
  })  : _lastProgressAt = startTime ?? DateTime.now(),
        _lastHeartbeatSentAt = startTime ?? DateTime.now();

  int get localPlayedMs => _localPlayedMs;
  int get lastPositionMs => _lastPositionMs;
  bool get isCompleted => _completed;
  bool get hasServerSession => sessionId != null;

  static WatchSessionStart? _standingDenial(MonetizationException error) => switch (WatchStandingIssue.fromReason(error.reason)) {
    WatchStandingIssue.restricted => WatchSessionStart.standingRestricted,
    WatchStandingIssue.unavailable => WatchSessionStart.standingUnavailable,
    null => null,
  };

  void _checkStanding(MonetizationException error) {
    if (_disposed) return;
    final denial = _standingDenial(error);
    if (denial == null) return;
    _disposed = true;
    onStandingDenied?.call(denial);
  }

  Future<WatchSessionStart> startServerSession() async {
    if (sessionId != null) return WatchSessionStart.started;
    try {
      final device = await DeviceSignals.collect();
      final data = await callNovaFunction('watchStartSession', {
        'contentId': contentId,
        'contentKind': contentKind,
        'episodeIndex': episodeIndex,
        'totalDurationMs': totalDurationMs,
        'deviceHash': device['idHash'] ?? '',
      });

      final id = (data['sessionId'] ?? '').toString();
      if (id.isEmpty) return WatchSessionStart.failed;
      sessionId = id;

      final limit = _asInt(data['limit'], 0);
      if (data['limit'] is num) {
        WatchQuotaService.instance.applyServerUsage(
          used: _asInt(data['used'], 0),
          limit: limit,
          remaining: _asInt(data['remaining'], 0),
          resetsAtMs: _asInt(data['resetsAtMs'], 0),
        );
      }
      return WatchSessionStart.started;
    } on MonetizationException catch (err) {
      if (_standingDenial(err) case final denial?) return denial;
      if (err.reason == 'daily_quota_exhausted') {
        return WatchSessionStart.quotaExhausted;
      }
      if (err.reason == 'device_quota_exhausted') {
        return WatchSessionStart.deviceQuotaExhausted;
      }
      if (err.reason == 'early_access_required') {
        return WatchSessionStart.earlyAccessRequired;
      }
      if (err.code == 'unavailable' ||
          err.code == 'unauthenticated' ||
          err.code == 'failed-precondition') {
        Logs.player.log('[WATCH_SESSION] session unavailable: ${err.reason}');
        return WatchSessionStart.unavailable;
      }
      Logs.player.log('[WATCH_SESSION] start session failed: $err');
      return WatchSessionStart.failed;
    } catch (err) {
      Logs.player.log('[WATCH_SESSION] start session failed: $err');
      return WatchSessionStart.failed;
    }
  }

  static int _asInt(dynamic v, int fallback) => v is num ? v.toInt() : fallback;

  void onProgressUpdate({
    required int positionMs,
    required bool isPlaying,
    required double speed,
    DateTime? now,
  }) {
    if (_disposed || _completed) return;

    final currentTime = now ?? DateTime.now();
    final elapsedMs = currentTime.difference(_lastProgressAt).inMilliseconds;
    final effSpeed = speed.clamp(0.25, 10.0);
    final ceilingMs = (elapsedMs * effSpeed * _driftFactor).ceil() + _graceMs;

    if (isPlaying && elapsedMs > 0) {
      final posDelta = positionMs - _lastPositionMs;
      if (posDelta > 0) {
        _localPlayedMs += math.min(posDelta, ceilingMs);
      }
    }

    if (totalDurationMs > 0 && _localPlayedMs > totalDurationMs) {
      _localPlayedMs = totalDurationMs;
    }

    _lastPositionMs = math.max(0, positionMs);
    _lastProgressAt = currentTime;

    final sinceHeartbeat = currentTime.difference(_lastHeartbeatSentAt);
    if (isPlaying && sinceHeartbeat >= _heartbeatInterval) {
      _lastHeartbeatSentAt = currentTime;
      unawaited(_sendHeartbeat(positionMs, effSpeed.toDouble()));
    }
  }

  Future<void> _sendHeartbeat(int positionMs, double speed) async {
    final sid = sessionId;
    if (sid == null) return;
    if (_disposed || _completed || _heartbeatInFlight) return;

    _heartbeatInFlight = true;
    try {
      await callNovaFunction('watchHeartbeat', {
        'sessionId': sid,
        'currentPositionMs': positionMs,
        'isPlaying': true,
        'speed': speed,
      });
    } on MonetizationException catch (error) {
      _checkStanding(error);
      Logs.player.log('[WATCH_SESSION] heartbeat rejected: ${error.reason}');
    } catch (err) {
      Logs.player.log('[WATCH_SESSION] heartbeat failed: $err');
    } finally {
      _heartbeatInFlight = false;
    }
  }

  bool isLocallyEligible({double threshold = 0.85}) {
    if (totalDurationMs <= 0) return false;
    return _localPlayedMs / totalDurationMs >= threshold;
  }

  Future<WatchSessionReward> completeSession({
    int? finalPositionMs,
    double speed = 1.0,
  }) async {
    if (_completed) {
      return const WatchSessionReward(
          awarded: false, reason: 'already_completed');
    }

    final pos = finalPositionMs ?? _lastPositionMs;
    onProgressUpdate(positionMs: pos, isPlaying: true, speed: speed);
    _completed = true;

    final sid = sessionId;
    if (sid == null) {
      return const WatchSessionReward(
          awarded: false, reason: 'no_server_session');
    }

    try {
      final data = await callNovaFunction('watchCompleteSession', {
        'sessionId': sid,
        'finalPositionMs': pos,
        'speed': speed,
      });
      final awarded = data['awarded'] == true;
      Logs.player.log('[WATCH_SESSION] complete result: awarded=$awarded');
      return WatchSessionReward(
        awarded: awarded,
        xpAwarded: _asInt(data['xpAwarded'], 0),
        orbsAwarded: _asInt(data['orbsAwarded'], 0),
        balance:
            data['balance'] is num ? (data['balance'] as num).toInt() : null,
        reason: data['reason']?.toString(),
      );
    } on MonetizationException catch (err) {
      _checkStanding(err);
      Logs.player.log('[WATCH_SESSION] complete rejected: ${err.reason}');
      return WatchSessionReward(awarded: false, reason: err.reason);
    } catch (err) {
      Logs.player.log('[WATCH_SESSION] complete session failed: $err');
      return const WatchSessionReward(awarded: false, reason: 'request_failed');
    }
  }

  void dispose() {
    _disposed = true;
  }
}
