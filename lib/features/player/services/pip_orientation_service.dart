import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:kumaanime/core/commons/systemBars.dart';

/// Manages fullscreen system UI chrome, device orientations, and wakelock
/// safely across screen lifecycle transitions so returning from sub-sheets
/// or popping the player never leaks immersive mode or locks orientations.
class PipOrientationService {
  PipOrientationService({
    this.defaultExitOrientations = const [
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ],
    this.enablePlatformCalls = true,
  });

  final List<DeviceOrientation> defaultExitOrientations;
  final bool enablePlatformCalls;

  bool _disposed = false;
  bool _isFullscreen = false;
  bool _wakelockActive = false;
  bool _brightnessChanged = false;

  bool get isFullscreen => _isFullscreen;
  bool get wakelockActive => _wakelockActive;

  Future<void> applyViewportMode({
    required bool fullscreen,
    required bool portraitShellAllowed,
    bool inPip = false,
  }) async {
    if (_disposed) return;
    _isFullscreen = fullscreen;
    if (!enablePlatformCalls || kIsWeb) return;

    if (inPip) return;
    await Future.wait([
      SystemChrome.setEnabledSystemUIMode(fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge),
      SystemChrome.setPreferredOrientations(fullscreen
          ? const [DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]
          : portraitShellAllowed ? const [DeviceOrientation.portraitUp] : defaultExitOrientations),
      fullscreen ? hideSystemBars() : showSystemBars(),
    ]);
  }

  Future<double> readBrightness(double fallback) async {
    if (_disposed || !enablePlatformCalls || kIsWeb) return fallback;
    try {
      return await ScreenBrightness.instance.application;
    } on PlatformException {
      return fallback;
    } on MissingPluginException {
      return fallback;
    }
  }

  Future<void> setBrightness(double value) async {
    if (_disposed || !enablePlatformCalls || kIsWeb) return;
    try {
      _brightnessChanged = true;
      await ScreenBrightness.instance.setApplicationScreenBrightness(value);
    } on PlatformException {
      _brightnessChanged = false;
    } on MissingPluginException {
      _brightnessChanged = false;
    }
  }

  Future<void> setWakelock(bool enable) async {
    if (_disposed) return;
    if (_wakelockActive == enable) return;
    _wakelockActive = enable;
    if (!enablePlatformCalls) return;
    try {
      await WakelockPlus.toggle(enable: enable);
    } catch (_) {
      // Ignored on platforms/tests without wakelock channel registered.
    }
  }

  Future<void> restoreOnExit() async {
    if (_disposed) return;
    _disposed = true;
    _isFullscreen = false;
    if (!enablePlatformCalls) return;
    if (_brightnessChanged) {
      unawaited(ScreenBrightness.instance.resetApplicationScreenBrightness().catchError((Object error) {
        debugPrint('Player brightness reset failed: $error');
      }));
    }
    final disableWakelock = _wakelockActive;
    _wakelockActive = false;
    try {
      await Future.wait([
        if (disableWakelock) WakelockPlus.toggle(enable: false),
        if (!kIsWeb) showSystemBars(),
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
        SystemChrome.setPreferredOrientations(defaultExitOrientations),
      ]);
    } on PlatformException catch (error) {
      debugPrint('Player viewport restoration failed: $error');
    } on MissingPluginException {
      // The engine may already have detached from the window.
    }
  }
}
