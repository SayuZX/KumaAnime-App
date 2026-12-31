import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:kumaanime/features/game/widgets/world_photo.dart';

import 'world_badges.dart';

/// Last known progress for the return/error screen. Not a save slot: never keep
/// replicas, equipment lists, account credentials, or a second v2 snapshot here.
final class NovaJourneySummary {
  String? _name;
  int? _level;
  int? _gold;
  int _quests = 0;
  bool? _online;
  String? _world;

  void update(Map<String, dynamic> data) {
    switch (data['type']) {
      case 'profile':
        final name = data['name'];
        if (name is String) _name = name;
        if (data['level'] case final num level) _level = level.toInt();
      case 'achievement':
        if (data['level'] case final num level) _level = level.toInt();
      case 'inventory':
        final items = data['items'];
        if (items is Map) {
          final gold = items['gold'];
          _gold = gold is num ? gold.toInt() : 0;
        }
      case 'quest_reward':
        if (data['ids'] case final List ids) _quests += ids.length;
      case 'network':
        _online = data['connected'] == true;
      case 'save':
        if (data['version'] == 2 && data['world'] is String) {
          _world = data['world'];
          _online = data['online'] == true;
        }
    }
  }

  String? get description {
    final parts = [
      if (_name != null) _name!,
      if (_level != null) 'Level $_level',
      if (_gold != null) '$_gold emas',
      if (_quests > 0) '$_quests misi selesai',
      if (_world == 'public') 'Aurelia',
      if (_online != null) _online! ? 'Daring' : 'Luring',
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

/// The channel has exactly one active game. The open call completes only after
/// Android returns to Flutter, not when the game window is first presented.
final class NovaWorldBridge {
  static const _channel = MethodChannel('kumaanime.app/nova_world');
  static NovaWorldBridge? _active;

  static Future<bool> available() async {
    try {
      return await _channel.invokeMethod<bool>('available') == true;
    } on MissingPluginException {
      return false;
    }
  }

  NovaWorldBridge({
    required this.sharePhoto,
    required this.refreshToken,
    required this.onSummary,
    required this.onLoaded,
    this.player,
  });

  final Future<void> Function(Uint8List) sharePhoto;
  final Future<String> Function() refreshToken;
  final void Function(Map<String, dynamic>) onSummary;
  final void Function() onLoaded;
  final ({String uid, String locale})? player;
  WorldBadgeBridge? _badges;
  final _haptics = Stopwatch();
  Map<String, Object?>? _boot;
  bool _loaded = false;
  bool _closing = false;
  bool _sharing = false;
  bool _refreshing = false;
  String? _error;

  bool get _live => identical(_active, this) && !_closing;

  Future<bool> open(Map<String, Object?> boot) async {
    if (_active != null || _closing) {
      throw PlatformException(
        code: 'busy',
        message: 'Nova World masih terbuka.',
      );
    }
    _active = this;
    _boot = boot;
    _channel.setMethodCallHandler(_receive);
    try {
      final logout = await _channel.invokeMethod<bool>('open');
      if (_error != null) {
        throw PlatformException(code: 'game_error', message: _error);
      }
      return _loaded && !_closing && logout == true;
    } finally {
      _active = null;
      _boot = null;
      _badges?.dispose();
      _badges = null;
      _channel.setMethodCallHandler(null);
    }
  }

  Future<void> close({String? error}) async {
    if (!_live) return;
    _closing = true;
    _boot = null;
    _error = error;
    await _channel.invokeMethod<void>('close');
  }

  Future<void> _send(Map<String, Object?> data) async {
    if (_live) await _channel.invokeMethod<void>('message', jsonEncode(data));
  }

  Future<void> _publishBadges(List<Map<String, String>> badges) async {
    try {
      await _send({'type': 'badges', 'badges': badges});
    } on PlatformException {
      // The game activity may have closed while an image was loading.
      return;
    }
  }

  Future<void> _receive(MethodCall call) async {
    if (!_live || call.method != 'message') return;
    final raw = call.arguments;
    if (raw is! String || raw.length > worldPhotoMaxChars + 128) return;
    final Object? data;
    try {
      data = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (data is! Map<String, dynamic>) return;
    final type = data['type'];
    if (type != 'photo' && raw.length > 64 * 1024) return;
    try {
      switch (type) {
        case 'error':
          final message = data['message'];
          await close(
            error: message is String && message.trim().isNotEmpty
                ? message
                : 'Nova World terhenti. Coba lagi.',
          );
        case 'ready':
          final boot = _boot;
          if (boot == null) return;
          _boot = null;
          await _send(boot);
        case 'loaded':
          if (_boot != null || _loaded) return;
          _loaded = true;
          onLoaded();
          if (player case final account?) {
            _badges = WorldBadgeBridge(account.uid, account.locale, _publishBadges)
              ..start();
          }
        case 'refresh_token':
          if (_boot != null || _refreshing) return;
          _refreshing = true;
          try {
            final token = await refreshToken();
            await _send({'type': 'token', 'token': token});
          } finally {
            _refreshing = false;
          }
        case 'profile':
        case 'inventory':
        case 'achievement':
        case 'quest_reward':
        case 'network':
        case 'save':
          if (_loaded || (type == 'network' && _boot == null)) onSummary(data);
        case 'haptic':
          if (!_loaded ||
              (_haptics.isRunning && _haptics.elapsedMilliseconds < 90)) {
            return;
          }
          _haptics
            ..reset()
            ..start();
          // MainActivity's decor is stopped: haptics need the foreground window.
          await _channel.invokeMethod<void>(
            'message',
            data['heavy'] == true ? 'heavy' : 'light',
          );
        case 'photo':
          if (!_loaded || _sharing) return;
          _sharing = true;
          try {
            await sharePhoto(decodeWorldPhoto(data['jpeg']));
          } on Exception {
            await _send({
              'type': 'status',
              'message': 'Foto tidak dapat dibagikan. Coba lagi.',
            });
          } finally {
            _sharing = false;
          }
      }
    } on PlatformException {
      await close(error: 'Koneksi ke permainan terputus. Coba lagi.');
    }
  }
}
