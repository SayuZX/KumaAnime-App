import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

import '../models/sticker_model.dart';

/// Use the Flutter image cache for the local WebP and the existing disk cache
/// for immutable CDN originals. Resizing via the disk cache drops WebP frames.
abstract final class StickerCacheService {
  static ImageProvider? original(
    StickerModel sticker,
    double pixels,
    String? room,
  ) {
    if (pixels <= 256) return null;
    final file = ResourceScope.file('stickers', sticker.original);
    if (file != null) return FileImage(file);
    final settings = NChatSettings.instance;
    final allowed = autoDownloadAllowed(
      NChatUsage.instance.network,
      wifi: settings.flag('autoWifi', room: room),
      mobile: settings.flag('autoMobile', room: room),
      roaming: settings.flag('autoRoaming', room: room),
      saver: settings.flag('dataSaver'),
      lowBandwidth: settings.flag('lowBandwidth'),
      thumbnail: false,
    );
    return allowed ? CachedNetworkImageProvider(sticker.assetUrl) : null;
  }
}
