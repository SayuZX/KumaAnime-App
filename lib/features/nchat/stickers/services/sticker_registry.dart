import 'package:kumaanime/core/messages/nova_greeting.dart';

import '../models/sticker_model.dart';

abstract final class StickerRegistry {
  static final greetings = List<StickerModel>.unmodifiable([
    StickerModel(
      packId: 'bunny',
      version: 1,
      name: 'wave',
      fileName: 'Bunny-01-Dadah',
      label: (s) => s.msgBunnyWave,
    ),
    StickerModel(
      packId: 'bunny',
      version: 1,
      name: 'jump',
      fileName: 'Bunny-02-Lompat',
      label: (s) => s.msgBunnyJump,
    ),
    StickerModel(
      packId: 'bunny',
      version: 1,
      name: 'wink',
      fileName: 'Bunny-03-Kedip',
      label: (s) => s.msgBunnyWink,
    ),
    StickerModel(
      packId: 'bunny',
      version: 1,
      name: 'peek',
      fileName: 'Bunny-04-Cilukba',
      label: (s) => s.msgBunnyPeek,
    ),
  ]);

  static final _byId = {for (final item in greetings) item.stickerId: item};

  static StickerModel? lookup(String id) => _byId[id];

  static Map<String, dynamic> metadata(String id) {
    final sticker = lookup(id);
    if (sticker == null && NovaGreeting.fromReference(id) == null) return const {};
    final size = sticker == null ? 512 : 256;
    return {
      'stickerId': id,
      'packId': sticker?.packId ?? 'greeting',
      'assetVersion': sticker?.version ?? 1,
      'format': 'webp',
      'animated': true,
      'width': size,
      'height': size,
    };
  }
  static bool registered(String id) =>
      _byId.containsKey(id) || NovaGreeting.fromReference(id) != null;
}
