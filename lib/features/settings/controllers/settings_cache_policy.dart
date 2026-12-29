import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:material_ui/material_ui.dart';

class SettingsCachePolicy with WidgetsBindingObserver {
  SettingsCachePolicy._();
  static final _observer = SettingsCachePolicy._();
  static bool _observing = false;

  static void start() {
    applyLimit();
    if (_observing) return;
    WidgetsBinding.instance.addObserver(_observer);
    _observing = true;
  }

  static void applyLimit() {
    final mb = (currentUserSettings?.maxCacheSizeMb ?? 512).clamp(128, 2048);
    PaintingBinding.instance.imageCache.maximumSizeBytes = mb * 1024 * 1024;
  }

  static void clearMemory() {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  }

  static Future<void> clearImages() async {
    clearMemory();
    await CachedNetworkImageProvider.defaultCacheManager.emptyCache();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached &&
        currentUserSettings?.autoClearCacheOnExit == true) {
      unawaited(_clearOnExit());
    }
  }

  Future<void> _clearOnExit() async {
    try {
      await clearImages();
    } on Exception catch (error) {
      Logs.app.log('Image cache cleanup failed on exit: ${error.runtimeType}');
    }
  }
}
