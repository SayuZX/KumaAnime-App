import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

const _tile = 256.0;
const _limit = 85.05112878;
const _tiles = String.fromEnvironment(
  'NOVA_OSM_TILES',
  defaultValue: 'https://tile.openstreetmap.org',
);
const _agent = 'Nova/5.0 (NChat; https://github.com/SayuZX/KumaAnime-App)';

Offset projectLocation(NChatLocationData point, int zoom) {
  final world = _tile * (1 << zoom);
  final rad = point.latitude.clamp(-_limit, _limit) * math.pi / 180;
  return Offset(
    (point.longitude + 180) / 360 * world,
    (1 - math.log(math.tan(rad) + 1 / math.cos(rad)) / math.pi) / 2 * world,
  );
}

NChatLocationData panLocation(
  NChatLocationData center,
  int zoom,
  Offset delta,
) {
  final at = projectLocation(center, zoom) - delta;
  final world = _tile * (1 << zoom);
  final n = math.pi * (1 - 2 * (at.dy / world).clamp(0.0, 1.0));
  return NChatLocationData(
    latitude: math.atan((math.exp(n) - math.exp(-n)) / 2) * 180 / math.pi,
    longitude: (at.dx / world * 360) % 360 - 180,
  );
}

/// Only on-screen tiles, with the shared HTTP cache and visible attribution.
class NChatMiniMap extends StatelessWidget {
  const NChatMiniMap({
    super.key,
    required this.center,
    this.marker,
    this.markerAt,
    this.zoom = 16,
    this.current,
    this.dark,
  });

  final NChatLocationData center;
  final NChatLocationData? markerAt, current;
  final Widget? marker;
  final int zoom;
  final bool? dark;
  static const _night = ColorFilter.matrix([
    -.77,
    0,
    0,
    0,
    223,
    0,
    -.72,
    0,
    0,
    220,
    0,
    0,
    -.64,
    0,
    212,
    0,
    0,
    0,
    1,
    0,
  ]);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final span = 1 << zoom;
    final origin = projectLocation(center, zoom);
    Offset relative(NChatLocationData point) {
      final diff = projectLocation(point, zoom) - origin;
      final world = span * _tile;
      return Offset((diff.dx + world / 2) % world - world / 2, diff.dy);
    }

    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth;
        final height = box.maxHeight;
        final left = origin.dx - width / 2;
        final top = origin.dy - height / 2;
        final tiles = <Widget>[];
        for (
          int ty = (top / _tile).floor();
          ty < (top + height) / _tile;
          ty++
        ) {
          if (ty < 0 || ty >= span) continue;
          for (
            int tx = (left / _tile).floor();
            tx < (left + width) / _tile;
            tx++
          ) {
            final url = '$_tiles/$zoom/${tx % span}/$ty.png';
            tiles.add(
              Positioned(
                key: ValueKey('$zoom/$tx/$ty'),
                left: tx * _tile - left,
                top: ty * _tile - top,
                width: _tile,
                height: _tile,
                child: CachedNetworkImage(
                  imageUrl: url,
                  httpHeaders: const {'User-Agent': _agent},
                  fit: BoxFit.cover,
                  fadeInDuration: NChatTokens.fast,
                  imageBuilder: (_, image) {
                    final tile = Image(
                      image: image,
                      fit: BoxFit.cover,
                      excludeFromSemantics: true,
                    );
                    return dark ?? colors.isDark
                        ? ColorFiltered(colorFilter: _night, child: tile)
                        : tile;
                  },
                  placeholder: (_, _) => ColoredBox(
                    color: colors.layerAlt,
                    child: Center(
                      child: AppIcon(
                        AppIcons.globe,
                        color: colors.strokeStrong,
                        size: AppIconSize.md,
                      ),
                    ),
                  ),
                  errorWidget: (_, _, _) => Center(
                    child: AppIcon(
                      AppIcons.locationOffline01,
                      color: colors.textSub,
                      size: AppIconSize.md,
                    ),
                  ),
                ),
              ),
            );
          }
        }
        final layer = Stack(fit: StackFit.expand, children: tiles);
        return ClipRect(
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: colors.layerAlt),
              ExcludeSemantics(child: layer),
              if (current case final here?)
                Center(
                  child: Transform.translate(
                    offset: relative(here),
                    child: Container(
                      height: AppSpacing.lg,
                      width: AppSpacing.lg,
                      decoration: BoxDecoration(
                        color: colors.sky,
                        shape: BoxShape.circle,
                        border: Border.all(color: colors.layer, width: 2),
                        boxShadow: AppTokens.shadow(2),
                      ),
                    ),
                  ),
                ),
              Center(
                child: Transform.translate(
                  offset: markerAt == null ? Offset.zero : relative(markerAt!),
                  child: marker ?? const NChatMapPin(),
                ),
              ),
              Align(
                alignment: AlignmentDirectional.bottomStart,
                child: Semantics(
                  link: true,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () async {
                      if (!await launchUrl(
                        Uri.https('www.openstreetmap.org', '/copyright'),
                        mode: LaunchMode.externalApplication,
                      )) {
                        AppNotification.warning(loc.ncLocationNoMaps);
                      }
                    },
                    child: Container(
                      height: AppSpacing.touchTarget,
                      alignment: AlignmentDirectional.bottomStart,
                      width: math.min(width, 212),
                      child: ColoredBox(
                        color: colors.layer,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.xs,
                          ),
                          child: Text(
                            '© OpenStreetMap contributors',
                            style: colors.typography.caption,
                            textScaler: MediaQuery.textScalerOf(context)
                                .clamp(maxScaleFactor: 1.3),
                          ),
                        ),
                      ),
                    ),
                  ),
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
  const NChatMapPin({super.key, this.child});
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      width: AppSpacing.touchTarget,
      height: AppSpacing.touchTarget,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: colors.accent,
        border: Border.all(color: colors.layer, width: 3),
        boxShadow: AppTokens.shadow(2),
      ),
      child: Center(
        child:
            child ??
            AppIcon(
              AppIcons.location01,
              size: AppIconSize.md,
              color: colors.onAccent,
            ),
      ),
    );
  }
}
