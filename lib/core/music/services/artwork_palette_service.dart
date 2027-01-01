import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/registry/responseCache.dart';
import 'package:kumaanime/core/music/models/music_models.dart';

/// Decode the same cached file used by TrackCover, without a second HTTP
/// client or full-resolution image. Failures leave the normal canvas intact.
class ArtworkPaletteService {
  ArtworkPaletteService._();

  static final instance = ArtworkPaletteService._();
  final _cache = ResponseCache(maxEntries: 64);

  static ImageProvider? coverProvider(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) return null;
    if (uri.isScheme('https') && uri.host.isNotEmpty && uri.userInfo.isEmpty) {
      return CachedNetworkImageProvider(url);
    }
    if (uri.isScheme('file') &&
        uri.authority.isEmpty &&
        uri.hasAbsolutePath &&
        !uri.hasQuery &&
        !uri.hasFragment) {
      return FileImage(File.fromUri(uri));
    }
    return null;
  }

  Future<MusicArtworkPalette?> extract(String url) =>
      _cache.getOrLoad(url, () async {
        final provider = coverProvider(url);
        if (provider == null) return null;
        return extractImage(provider);
      }, shouldCache: (value) => value != null);

  /// Local photo drafts must not become persistent cache keys. A preview
  /// can be disposed or switch photos before the first frame arrives.
  Future<MusicArtworkPalette?> extractImage(
    ImageProvider image, {
    Listenable? cancel,
  }) async {
    final stream = ResizeImage(
      image,
      width: 16,
      height: 16,
    ).resolve(ImageConfiguration.empty);
    final result = Completer<ImageInfo?>();
    void stop() {
      if (!result.isCompleted) result.complete(null);
    }

    final listener = ImageStreamListener((frame, _) {
      if (result.isCompleted) {
        frame.dispose();
      } else {
        result.complete(frame);
      }
    }, onError: (Object error, StackTrace? stack) => stop());
    cancel?.addListener(stop);
    stream.addListener(listener);
    ImageInfo? frame;
    try {
      frame = await result.future.timeout(
        const Duration(seconds: 6),
        onTimeout: () => null,
      );
    } finally {
      cancel?.removeListener(stop);
      stream.removeListener(listener);
    }
    if (frame == null) return null;
    try {
      final image = frame.image;
      final pixels = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (pixels == null) return null;
      // A single mean loses both hues of complementary covers. Cluster in
      // coarse hue bins, giving saturated pixels more weight than borders.
      final bins = List.generate(13, (_) => _Tone());
      for (var offset = 0; offset < pixels.lengthInBytes; offset += 4) {
        if (pixels.getUint8(offset + 3) < 200) continue;
        final r = pixels.getUint8(offset);
        final g = pixels.getUint8(offset + 1);
        final b = pixels.getUint8(offset + 2);
        final hsl = HSLColor.fromColor(Color.fromARGB(255, r, g, b));
        final chroma = hsl.saturation * (1 - (2 * hsl.lightness - 1).abs());
        final bin = chroma < .10 ? 12 : (hsl.hue / 30).round() % 12;
        bins[bin].add(r, g, b, .05 + chroma);
      }
      final primary = bins.reduce((a, b) => a.weight >= b.weight ? a : b);
      if (primary.weight == 0) return null;
      final base = primary.color;
      var second = base;
      var best = 0.0;
      for (final bin in bins) {
        if (bin == primary || bin.weight == 0) continue;
        final candidate = bin.color;
        final distance =
            (base.r - candidate.r).abs() +
            (base.g - candidate.g).abs() +
            (base.b - candidate.b).abs();
        final score = distance * bin.weight;
        if (score > best) {
          best = score;
          second = candidate;
        }
      }
      return MusicArtworkPalette(primary: base, secondary: second);
    } finally {
      frame.dispose();
    }
  }
}

class _Tone {
  double weight = 0, red = 0, green = 0, blue = 0;

  void add(int r, int g, int b, double w) {
    weight += w;
    red += w * r;
    green += w * g;
    blue += w * b;
  }

  Color get color => Color.fromARGB(
    255,
    (red / weight).round(),
    (green / weight).round(),
    (blue / weight).round(),
  );
}
