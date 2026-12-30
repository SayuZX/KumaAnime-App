import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:kumaanime/features/badges/badges.dart';

/// Artwork goes only to the local UI, never to the game save or multiplayer
/// server. Both hosts can display WebP without a second bundled catalog.
class WorldBadgeBridge {
  WorldBadgeBridge(this.uid, this.locale, this.send, {BadgeController? controller})
    : _controller = controller ?? BadgeController.instance;

  final String uid, locale;
  final void Function(List<Map<String, String>> badges) send;
  final BadgeController _controller;
  List<String> _ids = const [];
  int _revision = 0;

  void start() {
    _controller.addListener(_sync);
    _sync();
  }

  void dispose() {
    _revision++;
    _controller.removeListener(_sync);
  }

  void _sync() {
    final ids = _controller.owner == uid ? _controller.equipped : const <String>[];
    if (listEquals(ids, _ids)) return;
    _ids = ids;
    final revision = ++_revision;
    if (ids.isEmpty) {
      send(const []);
      return;
    }
    final entries = ids.map(_controller.entry).whereType<BadgeEntry>();
    unawaited(Future.wait(entries.where((entry) => entry.owned).map(_encode)).then((items) {
      if (revision != _revision || uid != _controller.owner) return;
      send(items.nonNulls.toList(growable: false));
    }));
  }

  Future<Map<String, String>?> _encode(BadgeEntry entry) async {
    try {
      final asset = entry.asset;
      final Uint8List bytes;
      if (BadgeRegistry.validCdnAsset(asset)) {
        final file = await DefaultCacheManager().getSingleFile(asset)
            .timeout(const Duration(seconds: 4));
        if (await file.length() > 64 * 1024) return null;
        bytes = await file.readAsBytes();
      } else {
        final data = await rootBundle.load(asset);
        bytes = Uint8List.sublistView(data);
      }
      return {'name': entry.name(locale), 'webp': base64Encode(bytes)};
    } on Exception {
      // Optional CDN artwork must not interrupt a local or offline session.
      return null;
    } on FlutterError {
      return null;
    }
  }
}
