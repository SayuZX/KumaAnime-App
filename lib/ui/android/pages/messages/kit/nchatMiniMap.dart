import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// A raster map preview stitched from OpenStreetMap tiles. Keeps the location
/// bubble and the picker honest without pulling in a full map plugin.
class NChatMiniMap extends StatelessWidget {
  const NChatMiniMap({
    super.key,
    required this.latitude,
    required this.longitude,
    this.zoom = 16,
    this.showPin = true,
    this.dimmed = false,
  });

  final double latitude;
  final double longitude;
  final int zoom;
  final bool showPin;
  final bool dimmed;

  static const double _tile = 256;
  static const String _agent = 'Nova/4.12 (NChat map preview)';

  static double _tileX(double lng, int zoom) =>
      (lng + 180.0) / 360.0 * math.pow(2, zoom);

  static double _tileY(double lat, int zoom) {
    final rad = lat * math.pi / 180.0;
    final value =
        (1.0 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) / 2.0;
    return value * math.pow(2, zoom);
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth.isFinite ? box.maxWidth : 260.0;
        final height = box.maxHeight.isFinite ? box.maxHeight : 150.0;
        final span = math.pow(2, zoom).toInt();
        final centerX = _tileX(longitude, zoom) * _tile;
        final centerY = _tileY(latitude, zoom) * _tile;
        final left = centerX - width / 2;
        final top = centerY - height / 2;
        final firstX = (left / _tile).floor();
        final lastX = ((left + width) / _tile).floor();
        final firstY = (top / _tile).floor();
        final lastY = ((top + height) / _tile).floor();

        final tiles = <Widget>[];
        for (var ty = firstY; ty <= lastY; ty++) {
          if (ty < 0 || ty >= span) continue;
          for (var tx = firstX; tx <= lastX; tx++) {
            final wrapped = ((tx % span) + span) % span;
            tiles.add(
              Positioned(
                left: tx * _tile - left,
                top: ty * _tile - top,
                width: _tile,
                height: _tile,
                child: CachedNetworkImage(
                  imageUrl:
                      'https://tile.openstreetmap.org/$zoom/$wrapped/$ty.png',
                  httpHeaders: const {'User-Agent': _agent},
                  fit: BoxFit.cover,
                  fadeInDuration: NChatTokens.fast,
                  placeholder: (context, url) =>
                      ColoredBox(color: palette.layerAlt),
                  errorWidget: (context, url, error) =>
                      ColoredBox(color: palette.layerAlt),
                ),
              ),
            );
          }
        }

        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: palette.layerAlt),
              ...tiles,
              if (dimmed)
                ColoredBox(color: Colors.black.withValues(alpha: 0.18)),
              if (showPin)
                Center(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 22),
                    child: NChatMapPin(),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class NChatMapPin extends StatelessWidget {
  const NChatMapPin({super.key, this.size = 40});

  final double size;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: NChatTokens.accent,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 10,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
          ),
          AppIcon(
            AppIcons.location01,
            size: size * 0.52,
            color: NChatTokens.onAccent,
          ),
        ],
      ),
    );
  }
}
