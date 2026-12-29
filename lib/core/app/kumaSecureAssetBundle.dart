import 'dart:convert';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/kumaHiddenAssets.dart';

class KumaSecureAssetBundle extends CachingAssetBundle {
  KumaSecureAssetBundle({this.baseBundle});
  final AssetBundle? baseBundle;

  static const _emptyJsonB64 = 'e30=';
  static const _transparentB64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=';

  static bool isSensitive(String key) {
    final l = key.toLowerCase();
    if (l.endsWith('keys.json')) return true;
    if (l.contains('assets/config/')) return true;
    if (l.contains('.kuma')) return true;
    if (l.contains('owner.jpg')) return true;
    if (l.contains('assets/img/')) return true;
    if (KumaHiddenAssets.toHide.contains(key)) return true;
    for (final h in KumaHiddenAssets.toHide) {
      if (key == h) return true;
      if (key.endsWith('/${h.split('/').last}')) return true;
    }
    return false;
  }

  @override
  Future<ByteData> load(String key) async {
    if (key.toLowerCase().endsWith('keys.json') && kReleaseMode) {
      final b = base64Decode(_emptyJsonB64);
      return ByteData.view(b.buffer);
    }
    if (isSensitive(key)) {
      try {
        final raw = KumaHiddenAssets.loadSync(key);
        if (raw != null && raw.isNotEmpty) return ByteData.sublistView(raw);
        final name = key.split('/').last;
        for (final hid in KumaHiddenAssets.toHide) {
          if (!hid.endsWith(name)) continue;
          final alt = KumaHiddenAssets.loadSync(hid);
          if (alt != null && alt.isNotEmpty) return ByteData.sublistView(alt);
        }
      } catch (_) {}
      if (kReleaseMode) {
        final ph = base64Decode(_transparentB64);
        return ByteData.view(ph.buffer);
      }
    }
    try {
      return await (baseBundle ?? rootBundle).load(key);
    } catch (_) {
      if (isSensitive(key)) {
        final ph = base64Decode(_transparentB64);
        return ByteData.view(ph.buffer);
      }
      rethrow;
    }
  }

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    if (key.toLowerCase().endsWith('keys.json') && kReleaseMode) return '{}';
    final d = await load(key);
    try {
      return utf8.decode(Uint8List.sublistView(d));
    } catch (_) {
      return '';
    }
  }

  @override
  Future<T> loadStructuredData<T>(String key, Future<T> Function(String v) parser) async {
    final isManifest = key == 'AssetManifest.json' ||
        key == 'AssetManifest.bin.json' ||
        key == 'AssetManifest.bin';
    if (isManifest) {
      try {
        final raw = await (baseBundle ?? rootBundle).loadString(key);
        final dec = jsonDecode(raw);
        if (dec is Map) {
          final m = Map<String, dynamic>.from(dec);
          m.removeWhere((k, _) {
            final low = k.toString().toLowerCase();
            if (low.contains('keys.json')) return true;
            if (low.contains('.kuma')) return true;
            if (low.contains('owner.jpg')) return true;
            if (low.contains('assets/config/')) return true;
            if (low.contains('assets/img/')) return true;
            if (KumaHiddenAssets.toHide.contains(k.toString())) return true;
            for (final h in KumaHiddenAssets.toHide) {
              if (low.endsWith('/${h.split('/').last.toLowerCase()}')) return true;
            }
            return false;
          });
          return await parser(jsonEncode(m));
        }
        if (dec is List) {
          final filtered = dec.where((e) {
            final ks = e.toString().toLowerCase();
            if (ks.contains('keys.json')) return false;
            if (ks.contains('.kuma')) return false;
            if (ks.contains('owner.jpg')) return false;
            if (ks.contains('assets/config/')) return false;
            if (ks.contains('assets/img/')) return false;
            return true;
          }).toList();
          return await parser(jsonEncode(filtered));
        }
      } catch (_) {}
    }
    if (key.toLowerCase().endsWith('keys.json') && kReleaseMode) {
      return await parser('{}');
    }
    return super.loadStructuredData(key, parser);
  }
}

class KumaAssetImage extends ImageProvider<KumaAssetImage> {
  const KumaAssetImage(this.assetPath, {this.scale = 1.0});
  final String assetPath;
  final double scale;

  @override
  Future<KumaAssetImage> obtainKey(ImageConfiguration c) =>
      SynchronousFuture<KumaAssetImage>(this);

  @override
  ImageStreamCompleter loadImage(KumaAssetImage key, ImageDecoderCallback decode) {
    return MultiFrameImageStreamCompleter(
      codec: _load(key, decode),
      scale: key.scale,
      debugLabel: key.assetPath,
    );
  }

  Future<ui.Codec> _load(KumaAssetImage key, ImageDecoderCallback decode) async {
    Future<ui.Codec> fromBytes(Uint8List b) async {
      final buf = await ui.ImmutableBuffer.fromUint8List(b);
      return decode(buf);
    }

    final direct = KumaHiddenAssets.loadSync(key.assetPath);
    if (direct != null && direct.length > 20) {
      try {
        return await fromBytes(direct);
      } catch (_) {}
    }
    final name = key.assetPath.split('/').last;
    for (final hid in KumaHiddenAssets.toHide) {
      if (!hid.endsWith(name)) continue;
      final alt = KumaHiddenAssets.loadSync(hid);
      if (alt == null || alt.length <= 20) continue;
      try {
        return await fromBytes(alt);
      } catch (_) {}
    }
    try {
      final bd = await KumaSecureAssetBundle().load(key.assetPath);
      final bytes = Uint8List.sublistView(bd);
      if (bytes.length > 20) return await fromBytes(bytes);
    } catch (_) {}
    try {
      final bd = await rootBundle.load(key.assetPath);
      return await fromBytes(Uint8List.sublistView(bd));
    } catch (_) {}
    final ph = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+ip1sAAAAASUVORK5CYII=');
    return fromBytes(ph);
  }

  @override
  bool operator ==(Object other) =>
      other is KumaAssetImage && other.assetPath == assetPath && other.scale == scale;

  @override
  int get hashCode => Object.hash(assetPath, scale);
}
