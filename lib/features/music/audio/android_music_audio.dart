import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class AndroidMusicAudio {
  static const _channel = MethodChannel('app.kumaanime/music');

  static Future<bool> hasEqualizer() => _invoke('hasEqualizer');
  static Future<bool> openEqualizer() => _invoke('openEqualizer');

  static Future<bool> _invoke(String method) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return await _channel.invokeMethod<bool>(method) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }
}
