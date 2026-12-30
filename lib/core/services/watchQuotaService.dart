import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/monetization/deviceSignals.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart' show MonetizationException;
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/core/monetization/remoteFlags.dart';

enum WatchStandingIssue {
  restricted,
  unavailable;

  static WatchStandingIssue? fromReason(String reason) => switch (reason) {
    'standing_restricted' => restricted,
    'standing_unavailable' => unavailable,
    _ => null,
  };
}

class WatchQuotaStatus {
  final bool allowed;
  final int used;
  final int limit;
  final int remaining;
  final int resetsAtMs;
  final bool isGuest;
  final bool fromServer;
  final bool deviceLimited;
  final bool unlimited;
  final WatchStandingIssue? standingIssue;

  const WatchQuotaStatus({
    required this.allowed,
    required this.used,
    required this.limit,
    required this.remaining,
    required this.resetsAtMs,
    required this.isGuest,
    required this.fromServer,
    this.deviceLimited = false,
    this.unlimited = false,
    this.standingIssue,
  });

  Duration get timeUntilReset {
    if (resetsAtMs <= 0) return Duration.zero;
    final diff = resetsAtMs - DateTime.now().millisecondsSinceEpoch;
    return diff <= 0 ? Duration.zero : Duration(milliseconds: diff);
  }
}

class WatchQuotaService {
  WatchQuotaService._();

  static final WatchQuotaService instance = WatchQuotaService._();

  static const String _legacyPrefix = 'watch_quota_';
  static const String _cacheKey = 'watch_quota_cache_v3';

  WatchQuotaStatus? _last;

  WatchQuotaStatus? get lastKnown => _last;

  bool get isGuest => FirebaseAuth.instance.currentUser?.isAnonymous ?? true;

  int get dailyLimit =>
      _last?.limit ??
      (isGuest
          ? RemoteFlags.instance.watchQuotaGuest
          : RemoteFlags.instance.watchQuotaLoggedIn);

  int get usedToday => _last?.used ?? 0;

  int get remaining => _last?.remaining ?? dailyLimit;

  Duration get timeUntilReset => _last?.timeUntilReset ?? Duration.zero;

  DateTime get resetsAt => DateTime.now().add(timeUntilReset);

  Future<void> init() async {
    await _loadCache();
  }

  Future<WatchQuotaStatus> fetchStatus() async {
    try {
      final device = await DeviceSignals.collect();
      final data = await callNovaFunction('watchGetQuota', {
        'deviceHash': device['idHash'] ?? '',
      });

      final status = statusFrom(data, fallbackLimit: dailyLimit, guest: isGuest);
      _last = status;
      unawaited(_saveCache(status));
      return status;
    } on MonetizationException catch (error) {
      final issue = WatchStandingIssue.fromReason(error.reason);
      if (issue == null) return _offlineStatus();
      return WatchQuotaStatus(
        allowed: false,
        used: 0,
        limit: dailyLimit,
        remaining: 0,
        resetsAtMs: 0,
        isGuest: isGuest,
        fromServer: issue == WatchStandingIssue.restricted,
        standingIssue: issue,
      );
    } catch (err) {
      Logs.app.log('[QUOTA] server check failed: $err');
      return _offlineStatus();
    }
  }

  static WatchQuotaStatus statusFrom(
    Map<String, dynamic> data, {
    required int fallbackLimit,
    required bool guest,
  }) {
    final limit = _asInt(data['limit'], fallbackLimit);
    final unlimited = data['unlimited'] == true || limit <= 0;
    final remaining = _asInt(data['remaining'], 0);
    return WatchQuotaStatus(
      allowed: unlimited || remaining > 0,
      used: _asInt(data['used'], 0),
      limit: limit,
      remaining: remaining,
      resetsAtMs: _asInt(data['resetsAtMs'], 0),
      isGuest: data['isGuest'] == true || guest,
      fromServer: true,
      deviceLimited: data['deviceTracked'] == true &&
          _asInt(data['deviceLimit'], 0) > 0 &&
          _asInt(data['deviceRemaining'], 1) <= 0,
      unlimited: unlimited,
    );
  }

  WatchQuotaStatus _offlineStatus() {
    final cached = _last;
    if (cached != null && cached.timeUntilReset > Duration.zero) {
      final status = WatchQuotaStatus(
        allowed: cached.unlimited || cached.remaining > 0,
        used: cached.used,
        limit: cached.limit,
        remaining: cached.remaining,
        resetsAtMs: cached.resetsAtMs,
        isGuest: isGuest,
        fromServer: false,
        deviceLimited: cached.deviceLimited,
        unlimited: cached.unlimited,
      );
      _last = status;
      return status;
    }

    final limit = dailyLimit;
    final status = WatchQuotaStatus(
      allowed: false,
      used: 0,
      limit: limit,
      remaining: 0,
      resetsAtMs: 0,
      isGuest: isGuest,
      fromServer: false,
      unlimited: limit <= 0,
    );
    _last = status;
    return status;
  }

  Future<bool> checkQuota() async {
    final status = await fetchStatus();
    return status.fromServer && status.allowed;
  }

  void applyServerUsage({
    required int used,
    required int limit,
    required int remaining,
    required int resetsAtMs,
    bool deviceLimited = false,
  }) {
    final status = WatchQuotaStatus(
      allowed: limit <= 0 || remaining > 0,
      used: used,
      limit: limit,
      remaining: remaining,
      resetsAtMs: resetsAtMs,
      isGuest: isGuest,
      fromServer: true,
      deviceLimited: deviceLimited,
      unlimited: limit <= 0,
    );
    _last = status;
    unawaited(_saveCache(status));
  }

  static int _asInt(dynamic v, int fallback) => v is num ? v.toInt() : fallback;

  Future<void> _loadCache() async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      await _pruneLegacyKeys(box);
      final raw = box.get(_cacheKey);
      if (raw is Map) {
        final resetsAtMs = _asInt(raw['resetsAtMs'], 0);
        if (resetsAtMs > DateTime.now().millisecondsSinceEpoch) {
          final limit = _asInt(raw['limit'], dailyLimit);
          _last = WatchQuotaStatus(
            allowed: limit <= 0 || _asInt(raw['remaining'], 0) > 0,
            used: _asInt(raw['used'], 0),
            limit: limit,
            remaining: _asInt(raw['remaining'], 0),
            resetsAtMs: resetsAtMs,
            isGuest: raw['isGuest'] == true,
            fromServer: false,
            deviceLimited: raw['deviceLimited'] == true,
            unlimited: limit <= 0,
          );
        }
      }
      if (box.isOpen) await box.close();
    } catch (err) {
      Logs.app.log('[QUOTA] cache load failed: $err');
    }
  }

  Future<void> _saveCache(WatchQuotaStatus status) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      await box.put(_cacheKey, {
        'used': status.used,
        'limit': status.limit,
        'remaining': status.remaining,
        'resetsAtMs': status.resetsAtMs,
        'isGuest': status.isGuest,
        'deviceLimited': status.deviceLimited,
      });
      if (box.isOpen) await box.close();
    } catch (err) {
      Logs.app.log('[QUOTA] cache save failed: $err');
    }
  }

  Future<void> _pruneLegacyKeys(Box<dynamic> box) async {
    final stale = box.keys
        .whereType<String>()
        .where((k) => k.startsWith(_legacyPrefix) && k != _cacheKey)
        .toList();
    if (stale.isEmpty) return;
    try {
      await box.deleteAll(stale);
    } catch (err) {
      Logs.app.log('[QUOTA] prune failed: $err');
    }
  }
}
