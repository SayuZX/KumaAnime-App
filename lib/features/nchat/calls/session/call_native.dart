import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

abstract final class CallNative {
  static const _calls = MethodChannel('nova/nchat/calls');
  static const _utils = MethodChannel('kumaanime.app/utils');
  static final inPip = ValueNotifier(false);
  static AppLocalizations? _loc;

  static void bind(AppLocalizations loc, VoidCallback restore) {
    _loc = loc;
    if (!Platform.isAndroid) return;
    _calls.setMethodCallHandler((event) async {
      final active = CallSessionManager.instance.forNativeAction(
        event.arguments,
      );
      switch (event.method) {
        case 'pip':
          inPip.value = event.arguments == true;
        case 'hangUp':
          await active?.leave();
        case 'restore':
          if (active != null) restore();
      }
    });
  }

  static void unbind() {
    _loc = null;
    if (Platform.isAndroid) _calls.setMethodCallHandler(null);
  }

  static Future<void> utils(String method, [Map<String, dynamic>? args]) async {
    if (!Platform.isAndroid) return;
    if (method == 'setCallMode' && args?['active'] == true && !canShowMedia)
      return;
    try {
      await _utils.invokeMethod<void>(method, args);
    } on PlatformException catch (error) {
      Logs.messages.log('Call $method: ${error.code}');
    }
  }

  static Future<bool> _invoke(String name, [Object? args]) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _calls.invokeMethod<bool>(name, args) ?? false;
    } on PlatformException catch (error) {
      Logs.messages.log('Call $name: ${error.code}');
      return false;
    }
  }

  static Future<bool> foreground({
    required String title,
    required bool video,
    bool? camera,
    bool projection = false,
  }) async {
    if (!Platform.isAndroid) return !projection;
    final loc = _loc;
    final active = CallSessionManager.instance.current;
    if (loc == null || active == null) return false;
    return _invoke('foreground', {
      'id': active.nativeId,
      'title': canShowMedia && title.isNotEmpty ? title : loc.ncCall,
      'body': projection
          ? loc.directSharing
          : (video ? loc.ncCallVideo : loc.ncCallVoice),
      'channel': loc.directOngoing,
      'end': loc.ncCallEnd,
      'video': camera ?? video,
      'projection': projection,
    });
  }

  static Future<void> stopForeground() async {
    await _invoke('stop');
  }

  static Future<void> autoPip(bool enabled) async {
    await _invoke('autoPip', enabled && canShowMedia);
  }

  static bool get canShowMedia {
    final guard = DeviceProtection.instance;
    return guard.ready && !guard.protected && !guard.policy.recents;
  }

  static Future<bool> enterPip() async =>
      canShowMedia && await _invoke('enterPip');
  static Future<bool> get supportsPip async =>
      canShowMedia && await _invoke('supportsPip');
  static Future<bool> get needsBluetoothPermission =>
      _invoke('bluetoothPermission');
}
