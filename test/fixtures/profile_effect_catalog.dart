import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/features/cosmetics/services/cosmetic_cdn_service.dart';

const aceEffect = 'effect_1220432740638523543';
const sweetheartEffect = 'effect_1459194821691572438';

/// Use the same two IDs in offline tests and in the full local CDN render.
void primeProfileEffects() {
  final cdn = NovaCosmeticCdnService.instance;
  const render = bool.fromEnvironment('NOVA_RENDER_CATALOG');
  if (render) {
    const base = 'output/cosmetics';
    final catalog = CosmeticItem.decode(
      File('$base/manifests/catalog-v3.1.json').readAsBytesSync(),
    );
    cdn.catalog.value = {
      for (final id in [aceEffect, sweetheartEffect]) id: catalog[id]!,
    };
    for (final item in cdn.catalog.value.values) {
      for (final asset in [item.thumbnail, item.motion]) {
        cdn.primeForTest(asset, File('$base/${asset.path}').readAsBytesSync());
      }
    }
    return;
  }

  CosmeticAsset prime(String folder, Uint8List data) {
    final hash = sha256.convert(data).toString();
    final asset = CosmeticAsset('$folder/$hash.webp', hash, data.length);
    cdn.primeForTest(asset, data);
    return asset;
  }

  final thumbnail = prime(
    'thumbnails',
    File('assets/decorations/thumbnails/headset.webp').readAsBytesSync(),
  );
  final motion = prime(
    'profile-effects',
    File('assets/decorations/animated/headset.webp').readAsBytesSync(),
  );
  cdn.catalog.value = {
    for (final (id, title, collection) in [
      (aceEffect, 'ACE Bundle', 'VALORANT Champions'),
      (sweetheartEffect, 'Sweetheart Bundle', 'LOVE XP'),
    ])
      id: CosmeticItem(
        id,
        title,
        collection,
        DecorationSlot.effect,
        thumbnail,
        motion,
      ),
  };
}
