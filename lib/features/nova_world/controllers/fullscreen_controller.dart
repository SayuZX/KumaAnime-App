import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

abstract final class FullscreenController {
  static const _window = MethodChannel('kumaanime.app/nova_world_window');

  static Future<Map<String, Object?>> capture() async {
    final state = await _window.invokeMapMethod<String, Object?>('capture');
    if (state == null ||
        state['orientations'] is! List ||
        (state['orientations'] as List).any(
          (item) => !DeviceOrientation.values.any((o) => o.name == item),
        ) ||
        (defaultTargetPlatform == TargetPlatform.android &&
            state['sdkInt'] is! int) ||
        state['top'] is! bool ||
        state['bottom'] is! bool ||
        state['immersive'] is! bool) {
      throw PlatformException(code: 'missing_window_state');
    }
    return state;
  }

  static Future<void> enter() async {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (defaultTargetPlatform == TargetPlatform.android) {
      await _window.invokeMethod<void>('enter');
    }
  }

  static Future<void> restore(Map<String, Object?> snapshot) async {
    final top = snapshot['top'] == true;
    final bottom = snapshot['bottom'] == true;
    final android = defaultTargetPlatform == TargetPlatform.android;
    try {
      if (snapshot['immersive'] == true) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } else if (top &&
          bottom &&
          (!android || (snapshot['sdkInt'] as int) >= 29)) {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
      } else {
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: [
            if (top) SystemUiOverlay.top,
            if (bottom) SystemUiOverlay.bottom,
          ],
        );
      }
    } finally {
      if (android) await _window.invokeMethod<void>('restore', snapshot);
    }
  }
}
