import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:kumaanime/features/player/services/pip_orientation_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

bool get desktopPlayer =>
    Platform.isWindows || Platform.isLinux || Platform.isMacOS;

/// Preserve the host window instead of creating another player/window for PiP.
final class CatalogViewport extends PipOrientationService {
  CatalogViewport() : super(enablePlatformCalls: !desktopPlayer);
  bool _closed = false;
  bool? _wasFull;
  ({Rect bounds, bool pinned, bool maximized})? _beforePip;
  Future<void> _pending = Future.value();
  bool hidden = false;

  @override
  Future<void> setWakelock(bool enable) => super.setWakelock(enable && !hidden);

  Future<void> _enqueue(Future<void> Function() action) {
    final op = _pending.then((_) => action());
    _pending = op
        .onError<PlatformException>((_, _) {})
        .onError<MissingPluginException>((_, _) {});
    return op;
  }

  @override
  Future<void> applyViewportMode({
    required bool fullscreen,
    required bool portraitShellAllowed,
    bool inPip = false,
  }) async {
    if (inPip || _closed) return;
    if (!desktopPlayer)
      return super.applyViewportMode(
        fullscreen: fullscreen,
        portraitShellAllowed: portraitShellAllowed,
      );
    await _enqueue(() async {
      _wasFull ??= await windowManager.isFullScreen();
      if (!_closed && _beforePip == null)
        await windowManager.setFullScreen(fullscreen);
    });
  }

  Future<void> setDesktopPip(bool enabled) => _enqueue(() async {
    if (_closed || enabled == (_beforePip != null)) return;
    if (!enabled) {
      await _restoreWindow();
      return;
    }
    _wasFull ??= await windowManager.isFullScreen();
    if (await windowManager.isFullScreen())
      await windowManager.setFullScreen(false);
    final maximized = await windowManager.isMaximized();
    if (maximized) await windowManager.unmaximize();
    _beforePip = (
      bounds: await windowManager.getBounds(),
      pinned: await windowManager.isAlwaysOnTop(),
      maximized: maximized,
    );
    try {
      await windowManager.setAlwaysOnTop(true);
      await windowManager.setSize(const Size(500, 300));
      await windowManager.setAlignment(Alignment.bottomRight);
    } on PlatformException {
      await _restoreWindow();
      rethrow;
    }
  });

  Future<void> _restoreWindow() async {
    final saved = _beforePip;
    if (saved == null) return;
    await windowManager.setAlwaysOnTop(saved.pinned);
    await windowManager.setBounds(saved.bounds);
    if (saved.maximized) await windowManager.maximize();
    _beforePip = null;
  }

  @override
  Future<void> restoreOnExit() async {
    _closed = true;
    await super.restoreOnExit();
    if (!desktopPlayer) return;
    await _pending;
    if (_wasFull == null) return;
    try {
      await _restoreWindow();
      await windowManager.setFullScreen(_wasFull!);
    } on PlatformException catch (error) {
      debugPrint('Window restoration failed: ${error.code}');
    }
  }
}
