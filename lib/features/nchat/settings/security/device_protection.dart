import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

@immutable
class LockPolicy {
  const LockPolicy({
    this.app = false,
    this.chat = false,
    this.recents = false,
    this.delay = 0,
  });
  static const delays = [0, 1, 5, 15];
  final bool app, chat, recents;
  final int delay;

  factory LockPolicy.decode(String? raw) {
    if (raw == null) return const LockPolicy();
    final json = jsonDecode(raw);
    if (json is! Map ||
        json['app'] is! bool ||
        json['chat'] is! bool ||
        json['recents'] is! bool) {
      throw const FormatException('invalid_lock_policy');
    }
    return LockPolicy(
      app: json['app'] as bool,
      chat: json['chat'] as bool,
      recents: json['recents'] as bool,
      delay: json['delay'] is int && delays.contains(json['delay'])
          ? json['delay'] as int
          : 0,
    );
  }

  String encode() => jsonEncode({
    'app': app,
    'chat': chat,
    'recents': recents,
    'delay': delay,
  });
  LockPolicy copyWith({bool? app, bool? chat, bool? recents, int? delay}) =>
      LockPolicy(
        app: app ?? this.app,
        chat: chat ?? this.chat,
        recents: recents ?? this.recents,
        delay: delay ?? this.delay,
      );
  bool expired(Duration elapsed) => elapsed >= Duration(minutes: delay);
}

final class ScreenCaptureActive implements Exception {
  const ScreenCaptureActive();
}

/// Only policy is persisted. Device PIN and biometric verification always run
/// in the OS credential sheet. No shared or synchronized PIN is needed.
class DeviceProtection extends ChangeNotifier {
  DeviceProtection._();
  static final instance = DeviceProtection._();
  static const _storage = FlutterSecureStorage();
  static const _channel = MethodChannel('nova/nchat/privacy');

  static Future<bool> isProtected(String uid) async {
    if (uid.isEmpty) return true;
    try {
      final policy = LockPolicy.decode(
        await _storage.read(key: 'nchat.protection.$uid'),
      );
      return policy.app || policy.chat;
    } on Exception {
      return true;
    }
  }

  final _auth = LocalAuthentication();
  final _elapsed = Stopwatch();
  LockPolicy _policy = const LockPolicy();
  String? _uid;
  bool _appOpen = false, _chatOpen = false;
  bool _prompting = false;
  bool _loading = false, _failed = false, _background = false;
  int _generation = 0;

  LockPolicy get policy => _policy;
  bool get protected => !ready || policy.app || policy.chat;
  bool get ready => !_loading && !_failed;
  bool get failed => _failed;
  bool get prompting => _prompting;
  bool get _android => defaultTargetPlatform == TargetPlatform.android;
  bool get supported => _android || defaultTargetPlatform == TargetPlatform.iOS;
  bool _sensitive = false;
  bool get sensitiveActive => _sensitive;
  bool get obscured =>
      _background && (policy.recents || protected || _sensitive);

  Future<T> sensitive<T>(
    Future<T> Function() action, {
    String? captureMessage,
  }) async {
    if (_sensitive) throw StateError('sensitive_view_active');
    _sensitive = true;
    notifyListeners();
    try {
      if (supported && !_secureActive) {
        await _secure(true, captureMessage: captureMessage);
      }
      return await action();
    } finally {
      try {
        if (_secureActive && (!_android || !policy.recents)) {
          await _secure(false);
        }
      } finally {
        _sensitive = false;
        notifyListeners();
      }
    }
  }

  bool locked({required bool chat}) =>
      chat ? policy.chat && !_chatOpen : policy.app && !_appOpen;

  Future<void> bind(String? uid, {bool retry = false}) async {
    if (_uid == uid && !retry) return;
    final generation = ++_generation;
    _uid = uid;
    _appOpen = _chatOpen = false;
    _policy = const LockPolicy();
    _failed = false;
    _loading = uid != null && supported;
    notifyListeners();
    try {
      if (_loading) {
        final raw = await _storage.read(key: 'nchat.protection.$uid');
        if (generation != _generation) return;
        _policy = LockPolicy.decode(raw);
      }
      if (_android && _secureActive != (policy.recents || _sensitive))
        await _secure(policy.recents || _sensitive);
    } on Exception {
      if (generation == _generation) _failed = uid != null;
    } finally {
      if (generation == _generation) {
        _loading = false;
        notifyListeners();
      }
    }
  }

  Future<void> retry() => bind(_uid, retry: true);

  bool _secureActive = false;
  Future<void> _secure(bool value, {String? captureMessage}) async {
    final allowed = await _channel.invokeMethod<bool>(
      'secure',
      _android ? value : {'enabled': value, 'message': captureMessage},
    );
    if (value && allowed == false) throw const ScreenCaptureActive();
    _secureActive = value;
  }

  Future<void> save(String uid, LockPolicy next) async {
    if (_uid != uid || !ready || !supported)
      throw const FormatException('account_changed');
    final generation = _generation;
    final changed = _android && !_sensitive && policy.recents != next.recents;
    if (changed) await _secure(next.recents);
    try {
      await _storage.write(key: 'nchat.protection.$uid', value: next.encode());
    } on Exception {
      if (changed && generation == _generation) await _secure(policy.recents);
      rethrow;
    }
    if (generation != _generation) return;
    _policy = next;
    _appOpen = true;
    _chatOpen = false;
    notifyListeners();
  }

  int _chatGeneration = 0;

  Future<bool> verify(
    String reason, {
    bool unlock = false,
    bool chat = false,
  }) async {
    if (_prompting || _uid == null || !ready || !supported) return false;
    final generation = _generation;
    final chatGeneration = _chatGeneration;
    _prompting = true;
    notifyListeners();
    try {
      if (!await _auth.isDeviceSupported() || generation != _generation) {
        return false;
      }
      final ok = await _auth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: false,
      );
      if (generation != _generation || !ok) return false;
      if (unlock) {
        if (chat) {
          if (chatGeneration != _chatGeneration) return false;
          _chatOpen = true;
        } else {
          _appOpen = true;
          _chatOpen = true;
        }
      }
      return true;
    } on Exception {
      return false;
    } finally {
      _prompting = false;
      notifyListeners();
    }
  }

  void closeChat() {
    _chatGeneration++;
    if (!policy.chat || !_chatOpen) return;
    _chatOpen = false;
    Future.microtask(notifyListeners);
  }

  void background(bool value) {
    if (_background == value) return;
    _background = value;
    if (value) {
      _elapsed
        ..reset()
        ..start();
    } else {
      _elapsed.stop();
      if (!_prompting && policy.expired(_elapsed.elapsed)) {
        _appOpen = _chatOpen = false;
      }
    }
    if (protected || policy.recents || _sensitive) notifyListeners();
  }
}
