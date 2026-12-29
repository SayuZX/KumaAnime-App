import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../controllers/fullscreen_controller.dart';
import '../controllers/orientation_controller.dart';

/// The application window is shared across routes. Consecutive game routes
/// inherit the original snapshot, never another game's landscape policy.
final class GameLifecycleService {
  static GameLifecycleService? _owner;
  static Map<String, Object?>? _before;
  static Future<void>? _pending;

  bool _disposed = false;
  bool _foreground = true;
  Timer? _keyboard;
  int _generation = 0;

  bool get _ownsWindow => identical(_owner, this) && !_disposed;

  Future<bool> _enqueue(Future<void> Function() operation) {
    final next = (_pending ?? Future<void>.value()).then((_) async {
      try {
        await operation();
        return true;
      } on PlatformException catch (error) {
        debugPrint('Nova World window: ${error.code}');
        return false;
      } on MissingPluginException catch (error) {
        debugPrint('Nova World window: ${error.message}');
        return false;
      }
    });
    final tail = next.then<void>((_) {});
    _pending = tail;
    tail.whenComplete(() {
      if (identical(_pending, tail)) _pending = null;
    });
    return next;
  }

  Future<bool> enter() async {
    if (_disposed) return false;
    _owner = this;
    _foreground = true;
    final generation = ++_generation;
    bool current() => _ownsWindow && _foreground && generation == _generation;
    final success = await _enqueue(() async {
      if (!current()) return;
      final state = _before ?? await FullscreenController.capture();
      if (!current()) return;
      _before = state;
      await OrientationController.enter();
      if (current()) await FullscreenController.enter();
    });
    if (!success && current()) await leave();
    return success && current();
  }

  void pause() {
    _foreground = false;
    _keyboard?.cancel();
  }

  void keyboardChanged(bool open) {
    _keyboard?.cancel();
    if (open ||
        !_ownsWindow ||
        !_foreground ||
        defaultTargetPlatform != TargetPlatform.android)
      return;
    // Android rejects changes for one second after dismissing the IME.
    _keyboard = Timer(const Duration(milliseconds: 1100), () {
      if (!_ownsWindow || !_foreground) return;
      unawaited(
        _enqueue(() async {
          if (_ownsWindow && _foreground) await FullscreenController.enter();
        }),
      );
    });
  }

  Future<void> leave() async {
    _keyboard?.cancel();
    _generation++;
    if (!_ownsWindow) return;
    _owner = null;
    await _enqueue(() async {
      final state = _before;
      if (_owner != null || state == null) return;
      _before = null;
      try {
        await OrientationController.restore(state);
      } finally {
        await FullscreenController.restore(state);
      }
    });
  }

  void dispose() {
    if (_disposed) return;
    unawaited(leave());
    _disposed = true;
  }
}
