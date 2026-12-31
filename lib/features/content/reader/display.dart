import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/core/commons/systemBars.dart';
import 'package:screen_brightness/screen_brightness.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'images.dart';
import 'reading.dart';

class ReaderDisplay {
  ReaderDisplay(this.step, this.failure);
  final void Function(int) step;
  final void Function() failure;
  bool lowMemory = false;
  double? brightness, _priorBrightness;
  bool _closed = false, _wake = false, _hadWake = false, _changed = false;
  bool? _volume, _hidden;
  ReaderLock? _lock;
  bool get mobile => Platform.isAndroid || Platform.isIOS;

  Future<void> start() async {
    if (Platform.isAndroid) {
      readerChannel.setMethodCallHandler((call) async {
        if (call.method == 'step' && _volume == true && !_closed)
          step(call.arguments as int);
      });
      try {
        lowMemory =
            (await readerChannel.invokeMethod<int>('heapMb') ?? 0) < 256;
      } on PlatformException {
        lowMemory = true;
      } on MissingPluginException {
        lowMemory = true;
      }
    }
    if (_closed) return;
    try {
      _hadWake = await WakelockPlus.enabled;
    } on Exception {
      _hadWake = false;
    }
    if (!mobile || _closed) return;
    try {
      final screen = ScreenBrightness.instance;
      brightness = await screen.application;
      if (await screen.hasApplicationScreenBrightnessChanged) {
        _priorBrightness = brightness;
      }
    } on Exception {
      brightness = null;
    }
  }

  Future<void> _attempt(Future<void> action) async {
    try {
      await action;
    } on Exception {
      if (!_closed) failure();
    }
  }

  void setBrightness(double value) {
    if (_closed) return;
    brightness = value;
    _changed = true;
    unawaited(
      _attempt(ScreenBrightness.instance.setApplicationScreenBrightness(value)),
    );
  }

  void apply(
    ReaderSettings settings, {
    required bool active,
    required bool immersive,
    required bool intercept,
  }) {
    if (_closed) return;
    final wake = active && settings.awake && !_hadWake;
    if (wake != _wake) {
      _wake = wake;
      unawaited(_attempt(WakelockPlus.toggle(enable: wake)));
    }
    final volume = active && intercept && settings.volume;
    if (Platform.isAndroid && volume != _volume) {
      _volume = volume;
      unawaited(_attempt(readerChannel.invokeMethod<void>('volume', volume)));
    }
    if (!mobile) return;
    final lock = active ? settings.lock : ReaderLock.system;
    if (lock != _lock) {
      _lock = lock;
      unawaited(
        _attempt(
          SystemChrome.setPreferredOrientations(switch (lock) {
            ReaderLock.system => const [],
            ReaderLock.portrait => const [DeviceOrientation.portraitUp],
            ReaderLock.landscape => const [
              DeviceOrientation.landscapeLeft,
              DeviceOrientation.landscapeRight,
            ],
          }),
        ),
      );
    }
    final hidden = active && immersive;
    if (hidden != _hidden) {
      _hidden = hidden;
      unawaited(
        _attempt(
          SystemChrome.setEnabledSystemUIMode(
            hidden ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
          ),
        ),
      );
      unawaited(hidden ? hideSystemBars() : showSystemBars());
    }
  }

  void pause() {
    if (_changed) {
      final screen = ScreenBrightness.instance;
      final prior = _priorBrightness;
      unawaited(
        _attempt(
          prior == null
              ? screen.resetApplicationScreenBrightness()
              : screen.setApplicationScreenBrightness(prior),
        ),
      );
    }
    release();
  }

  void resume() {
    _hidden = null;
    if (_changed && brightness != null) setBrightness(brightness!);
  }

  void release() {
    if (Platform.isAndroid)
      unawaited(_attempt(readerChannel.invokeMethod<void>('release')));
  }

  void close(ReaderSettings settings) {
    apply(settings, active: false, immersive: false, intercept: false);
    _closed = true;
    if (Platform.isAndroid) readerChannel.setMethodCallHandler(null);
    pause();
  }
}
