import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';

class AndroidFxChannel {
  static const _channel = MethodChannel('kumaanime.app/audiofx');
  static void Function(String key, String name)? _deviceHandler;
  static bool _handlerInstalled = false;
  static final status =
      ValueNotifier<Map<dynamic, dynamic>>(const {'mode': 'idle'});
  static int _sessionId = 0;
  static int _generation = 0;

  static void _updateStatus(Map<dynamic, dynamic> value) {
    status.value = Map.unmodifiable(value);
  }

  static void publishPlayerStatus(Map<dynamic, dynamic> value) {
    _updateStatus(value);
  }

  static void notifyUnavailable(String reason) {
    _updateStatus({'mode': 'off', 'error': reason});
  }

  static void setDeviceChangedHandler(
      void Function(String key, String name) handler) {
    _deviceHandler = handler;
    _installHandler();
  }

  static void _installHandler() {
    if (_handlerInstalled) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onAudioDeviceChanged') {
        final args = (call.arguments as Map?) ?? {};
        final key = args['key']?.toString() ?? '';
        final name = args['name']?.toString() ?? '';
        if (key.isNotEmpty) _deviceHandler?.call(key, name);
      } else if (call.method == 'onFxStatusChanged' && call.arguments is Map) {
        final value = call.arguments as Map;
        if (value['sessionId'] == _sessionId) _updateStatus(value);
      }
    });
  }

  static Map<String, dynamic> arguments(AudioFxSettings settings) => {
        'enabled': settings.enabled,
        'bandFreqs': FxBands.centersFor(settings.bandCount),
        'bandGains': settings.bandGainsDb,
        'preampDb': settings.preampDb,
        'virtualizer': settings.virtualizerStrength,
        'dialogue': settings.dialogueEnhance,
      };

  static String get lastMode => status.value['mode'] as String? ?? 'idle';
  static String? get lastError => status.value['error'] as String?;
  static Future<bool> attach(int sessionId) async {
    final generation = ++_generation;
    _sessionId = sessionId;
    _installHandler();
    _updateStatus(const {'mode': 'idle'});
    if (sessionId <= 0) {
      notifyUnavailable('Invalid audio session');
      return false;
    }
    try {
      final ok =
          await _channel.invokeMethod('attach', {'sessionId': sessionId});
      if (generation != _generation) return false;
      if (ok != true) notifyUnavailable('Audio session unavailable');
      return ok == true;
    } catch (e) {
      if (generation == _generation) notifyUnavailable('$e');
      Logs.player.log('[FX] attach failed: $e');
      return false;
    }
  }

  static Future<void> detach() async {
    ++_generation;
    _sessionId = 0;
    _updateStatus(const {'mode': 'idle'});
    try {
      await _channel.invokeMethod('detach');
    } catch (e) {
      Logs.player.log("[FX] detach failed: $e");
    }
  }

  static Future<String> applyFx(AudioFxSettings s) async {
    final generation = _generation;
    try {
      final res = await _channel.invokeMethod('applyFx', arguments(s));
      if (generation != _generation) return lastMode;
      if (res is Map) {
        _updateStatus(res);
        Logs.player.log('[FX] mode=$lastMode error=$lastError');
        return lastMode;
      }
      notifyUnavailable('Unexpected audio effect response');
      return lastMode;
    } catch (e) {
      if (generation == _generation) notifyUnavailable('$e');
      Logs.player.log('[FX] applyFx failed: $e');
      return lastMode;
    }
  }

  static Future<Map<String, String>?> getActiveAudioDevice() async {
    try {
      final res = await _channel.invokeMethod('getActiveAudioDevice');
      if (res is Map) {
        return res.map((k, v) => MapEntry(k.toString(), v?.toString() ?? ''));
      }
      return null;
    } catch (_) {
      return null;
    }
  }
}
