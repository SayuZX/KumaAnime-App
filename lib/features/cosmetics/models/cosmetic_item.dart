import 'dart:convert';
import 'dart:typed_data';

import '../../avatar_decoration/models/decoration_model.dart';

class CosmeticAsset {
  const CosmeticAsset(this.path, this.sha256, this.bytes);
  final String path, sha256;
  final int bytes;

  static final digest = RegExp(r'^[0-9a-f]{64}$');

  factory CosmeticAsset.parse(Map row, String directory) {
    final hash = row['sha256'];
    final length = row['bytes'];
    final maxBytes = directory == 'thumbnails' ? 512 << 10 : 8 << 20;
    if (hash is! String ||
        !digest.hasMatch(hash) ||
        row['path'] != '$directory/$hash.webp' ||
        length is! int ||
        length < 12 ||
        length > maxBytes) {
      throw const FormatException('Invalid cosmetic asset');
    }
    return CosmeticAsset(row['path'], hash, length);
  }
}

class CosmeticItem {
  const CosmeticItem(
    this.id,
    this.title,
    this.collection,
    this.slot,
    this.thumbnail,
    this.motion,
  );
  final String id, title, collection;
  final DecorationSlot slot;
  final CosmeticAsset thumbnail, motion;

  static final _id = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  static Map<String, CosmeticItem> decode(Uint8List bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map ||
        data['version'] != '3.1' ||
        data['items'] is! List ||
        (data['items'] as List).length > 2500) {
      throw const FormatException('Invalid cosmetics catalog');
    }
    final items = <String, CosmeticItem>{};
    for (final row in data['items'] as List) {
      final id = row['id'] as String;
      if (activeDecorationId(id) != id) continue;
      final slot = DecorationSlot.values.byName(row['slot']);
      final (prefix, folder) = switch (slot) {
        DecorationSlot.avatar => ('', 'avatar-decorations'),
        DecorationSlot.effect => ('effect_', 'profile-effects'),
        DecorationSlot.nameplate => ('nameplate_', 'nameplates'),
      };
      if (!_id.hasMatch(id) ||
          !id.startsWith(prefix) ||
          id == prefix ||
          id == 'none' ||
          items.containsKey(id) ||
          (slot == DecorationSlot.avatar &&
              (id.startsWith('nameplate_') || id.startsWith('effect_')))) {
        throw FormatException('Invalid cosmetic ID: $id');
      }
      String text(String key) {
        final value = (row[key] as String).trim();
        if (value.isEmpty || value.length > 100) throw FormatException(key);
        return value;
      }

      final collection = text('collection');
      switch ((slot, collection.toLowerCase())) {
        case (DecorationSlot.avatar, 'nature' || 'seasonal'):
        case (DecorationSlot.effect, 'seasonal' || 'nova' || 'nova originals'):
          continue;
        default:
          break;
      }
      items[id] = CosmeticItem(
        id,
        text('title'),
        collection,
        slot,
        CosmeticAsset.parse(row['thumbnail'], 'thumbnails'),
        CosmeticAsset.parse(row['motion'], folder),
      );
    }
    return Map.unmodifiable(items);
  }
}
