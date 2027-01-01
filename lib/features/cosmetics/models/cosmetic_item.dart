import 'dart:convert';
import 'dart:typed_data';

import '../../avatar_decoration/models/decoration_model.dart';

class CosmeticAsset {
  const CosmeticAsset(this.path, this.sha256, this.bytes);
  final String path, sha256;
  final int bytes;

  static final digest = RegExp(r'^[0-9a-f]{64}$');

  factory CosmeticAsset.parse(Object? row, String directory, {bool png = false}) {
    if (row is! Map) throw const FormatException('Missing cosmetic asset');
    final hash = row['sha256'];
    final length = row['bytes'];
    final maxBytes = png ? 24 << 20 : directory == 'thumbnails' ? 512 << 10 : 8 << 20;
    if (hash is! String || !digest.hasMatch(hash) ||
        row['path'] != '$directory/$hash.${png ? 'png' : 'webp'}' ||
        length is! int || length < 12 || length > maxBytes) {
      throw const FormatException('Invalid cosmetic asset');
    }
    return CosmeticAsset(row['path'], hash, length);
  }
}

int _integer(Object? value, String field, {int min = 0, int max = 3600000}) {
  if (value is! int || value < min || value > max) throw FormatException(field);
  return value;
}

/// Milliseconds on the shared effect clock. Equal z-indices keep file order.
class CosmeticLayer {
  const CosmeticLayer({required this.motion, required this.start, required this.duration,
    required this.loop, required this.loopDelay, required this.zIndex});

  final CosmeticAsset motion;
  final int start, duration, loopDelay, zIndex;
  final bool loop;

  factory CosmeticLayer.parse(Object? row) {
    if (row is! Map || row['loop'] is! bool) throw const FormatException('Invalid layer');
    return CosmeticLayer(
      motion: CosmeticAsset.parse(row['motion'], 'profile-effects', png: true),
      start: _integer(row['start'], 'start'),
      duration: _integer(row['duration'], 'duration', min: 1),
      loop: row['loop'],
      loopDelay: _integer(row['loopDelay'], 'loopDelay'),
      zIndex: _integer(row['zIndex'], 'zIndex', min: -32768, max: 32767),
    );
  }

  /// The half-open interval [start, start + duration) excludes the delay.
  ({int cycle, int offset})? position(int elapsedMs) {
    final time = elapsedMs - start;
    if (time < 0 || (!loop && time >= duration)) return null;
    // With no delay the gallery keeps the image mounted. Its APNG play count
    // controls the loop, including one-shot intros with a persistent last frame.
    if (loop && loopDelay == 0) return (cycle: 0, offset: time);
    final period = duration + loopDelay;
    final local = time % period;
    return local < duration ? (cycle: time ~/ period, offset: local) : null;
  }
}

class CosmeticItem {
  const CosmeticItem(this.id, this.title, this.collection, this.slot,
    this.thumbnail, this.motion, {this.layers = const [], this.releasedAt = 0});

  final String id, title, collection;
  final DecorationSlot slot;
  final CosmeticAsset thumbnail, motion;
  final List<CosmeticLayer> layers;
  final int releasedAt;
  bool get original => motion.path.endsWith('.png');

  static final _id = RegExp(r'^[a-z0-9][a-z0-9_-]{0,63}$');

  static Map<String, CosmeticItem> decode(Uint8List bytes) {
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map || (data['version'] != '3.1' && data['version'] != '4') ||
        data['items'] is! List || (data['items'] as List).length > 2500) {
      throw const FormatException('Invalid cosmetics catalog');
    }
    final originals = data['version'] == '4';
    final items = <String, CosmeticItem>{};
    for (final row in data['items'] as List) {
      if (row is! Map || row['id'] is! String) throw const FormatException('Invalid item');
      final id = row['id'] as String;
      if (activeDecorationId(id) != id) continue;
      final slot = switch (row['slot']) {
        'avatar' => DecorationSlot.avatar,
        'effect' => DecorationSlot.effect,
        'nameplate' => DecorationSlot.nameplate,
        _ => throw const FormatException('Invalid slot'),
      };
      final (prefix, folder) = switch (slot) {
        DecorationSlot.avatar => ('', 'avatar-decorations'),
        DecorationSlot.effect => ('effect_', 'profile-effects'),
        DecorationSlot.nameplate => ('nameplate_', 'nameplates'),
      };
      if (!_id.hasMatch(id) || !id.startsWith(prefix) || id == prefix || id == 'none' ||
          items.containsKey(id) || (slot == DecorationSlot.avatar &&
              (id.startsWith('nameplate_') || id.startsWith('effect_') || id == 'avatar_'))) {
        throw FormatException('Invalid cosmetic ID: $id');
      }
      String text(String key) {
        final value = row[key];
        if (value is! String || value.trim().isEmpty || value.length > 100) throw FormatException(key);
        return value.trim();
      }
      final collection = text('collection');
      switch ((slot, collection.toLowerCase())) {
        case (DecorationSlot.avatar, 'nature' || 'seasonal'):
        case (DecorationSlot.effect, 'seasonal' || 'nova' || 'nova originals'):
          continue;
        default:
          break;
      }
      List<CosmeticLayer> layers = const [];
      final CosmeticAsset motion;
      if (originals && slot == DecorationSlot.effect) {
        final raw = row['layers'];
        if (raw is! List || raw.isEmpty || raw.length > 8 || row.containsKey('motion')) {
          throw FormatException('Invalid layers for $id');
        }
        final ordered = <CosmeticLayer>[];
        var bytes = 0;
        for (final value in raw) {
          final layer = CosmeticLayer.parse(value);
          bytes += layer.motion.bytes;
          if (bytes > 32 << 20) throw FormatException('Effect too large: $id');
          var index = ordered.length;
          while (index > 0 && ordered[index - 1].zIndex > layer.zIndex) { index--; }
          ordered.insert(index, layer);
        }
        layers = List.unmodifiable(ordered);
        motion = layers.first.motion;
      } else {
        if (row.containsKey('layers')) throw FormatException('Unexpected layers: $id');
        motion = CosmeticAsset.parse(row['motion'], folder, png: originals && slot == DecorationSlot.avatar);
      }
      items[id] = CosmeticItem(id, text('title'), collection, slot,
        CosmeticAsset.parse(row['thumbnail'], 'thumbnails'), motion,
        layers: layers, releasedAt: _integer(row['releasedAt'] ?? 0, 'releasedAt', max: 253402300799999));
    }
    if (originals && items.isEmpty) throw const FormatException('Empty release');
    return Map.unmodifiable(items);
  }
}
