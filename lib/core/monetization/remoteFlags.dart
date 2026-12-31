import 'dart:async';
import 'dart:convert';

import 'package:firebase_remote_config/firebase_remote_config.dart';
import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';

class RemoteFlagKeys {
  static const String subscriptionPageEnabled = 'subscription_page_enabled';
  static const String cardEvents = 'nova_card_events';
  static const String seasonalEnabled = 'nova_seasonal_enabled';
  static const String authenticatorEnrollment = 'nova_totp_enrollment';
  static const String subscriptionTesterIds = 'subscription_tester_ids';
  static const String subscriptionTesterRoles = 'subscription_tester_roles';
  static const String watchQuotaGuest = 'watch_quota_guest';
  static const String watchQuotaLoggedIn = 'watch_quota_logged_in';
}

class RemoteFlags {
  RemoteFlags._();

  static final RemoteFlags instance = RemoteFlags._();

  static const Map<String, Object> defaults = {
    RemoteFlagKeys.subscriptionPageEnabled: false,
    RemoteFlagKeys.cardEvents: '[]',
    RemoteFlagKeys.seasonalEnabled: true,
    RemoteFlagKeys.authenticatorEnrollment: false,
    RemoteFlagKeys.subscriptionTesterIds: '[]',
    RemoteFlagKeys.subscriptionTesterRoles: '[]',
    RemoteFlagKeys.watchQuotaGuest: 3,
    RemoteFlagKeys.watchQuotaLoggedIn: 6,
  };

  final ValueNotifier<int> revision = ValueNotifier<int>(0);

  FirebaseRemoteConfig? _config;
  StreamSubscription<RemoteConfigUpdate>? _updates;
  bool _started = false;

  bool get _supported =>
      FirebaseBootstrap.initialized && FirebaseBootstrap.supportsMobile;

  Future<void> init() async {
    if (_started || !_supported) return;
    _started = true;
    try {
      final config = FirebaseRemoteConfig.instance;
      await config.setConfigSettings(
        RemoteConfigSettings(
          fetchTimeout: const Duration(seconds: 8),
          minimumFetchInterval: kDebugMode
              ? const Duration(minutes: 1)
              : const Duration(hours: 1),
        ),
      );
      await config.setDefaults(defaults);
      _config = config;
      _bump();
      unawaited(_fetch(config));
      _updates = config.onConfigUpdated.listen(
        (_) async {
          try {
            await config.activate();
            _bump();
          } catch (err) {
            Logs.app.log('[REMOTE CONFIG] activate failed: $err');
          }
        },
        onError: (Object err) {
          Logs.app.log('[REMOTE CONFIG] realtime updates failed: $err');
        },
      );
    } catch (err) {
      Logs.app.log('[REMOTE CONFIG] fetch failed, using defaults: $err');
    }
  }

  Future<void> _fetch(FirebaseRemoteConfig config) async {
    try {
      await config.fetchAndActivate().timeout(const Duration(seconds: 10));
      _bump();
    } catch (err) {
      Logs.app.log('[REMOTE CONFIG] fetch failed, using defaults: $err');
    }
  }

  Future<void> setIdentity(String? uid) async {
    final config = _config;
    if (config == null) return;
    try {
      await config.setCustomSignals({'uid': uid});
      await config.fetchAndActivate().timeout(const Duration(seconds: 10));
      _bump();
    } catch (err) {
      Logs.app.log('[REMOTE CONFIG] identity refresh failed: $err');
    }
  }

  void _bump() => revision.value = revision.value + 1;

  bool getBool(String key) {
    final config = _config;
    if (config == null) return defaults[key] == true;
    try {
      return config.getBool(key);
    } catch (_) {
      return defaults[key] == true;
    }
  }

  int getInt(String key) {
    final config = _config;
    if (config == null) return (defaults[key] as int?) ?? 0;
    try {
      return config.getInt(key);
    } catch (_) {
      return (defaults[key] as int?) ?? 0;
    }
  }

  String get cardEvents =>
      _config?.getString(RemoteFlagKeys.cardEvents) ?? '[]';

  List<String> getStringList(String key) {
    final config = _config;
    final raw = config == null
        ? defaults[key]?.toString() ?? ''
        : config.getString(key);
    return parseStringList(raw);
  }

  static List<String> parseStringList(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return const [];
    try {
      final decoded = jsonDecode(text);
      if (decoded is List) {
        return decoded
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
      }
    } catch (_) {}
    return text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  bool get subscriptionPageEnabled =>
      getBool(RemoteFlagKeys.subscriptionPageEnabled);
  List<String> get subscriptionTesterIds =>
      getStringList(RemoteFlagKeys.subscriptionTesterIds);
  List<String> get subscriptionTesterRoles =>
      getStringList(RemoteFlagKeys.subscriptionTesterRoles);
  int get watchQuotaGuest => getInt(RemoteFlagKeys.watchQuotaGuest);
  int get watchQuotaLoggedIn => getInt(RemoteFlagKeys.watchQuotaLoggedIn);

  Future<void> dispose() async {
    await _updates?.cancel();
    _updates = null;
  }
}
