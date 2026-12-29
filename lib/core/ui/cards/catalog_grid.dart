import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/feedback/shimmer.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

double get catalogScale =>
    (currentUserSettings?.cardScale ?? 1.0).clamp(0.85, 1.15);

double posterCaptionHeight(BuildContext context, {bool metadata = true}) {
  final scaler = MediaQuery.textScalerOf(context);
  return 10 +
      scaler.scale(14) * 2.5 +
      (metadata ? 4 + scaler.scale(12) * 1.3 : 0);
}

/// Size the artwork from the actual tile width, not the maximum before rounding.
class CatalogGrid extends SliverGridDelegate {
  final double caption;
  final double scale;
  final int? filmColumns;
  final bool compact;

  CatalogGrid(
    BuildContext context, {
    bool metadata = true,
    this.compact = false,
    bool film = false,
  }) : caption = posterCaptionHeight(context, metadata: metadata),
       scale = film ? AppTokens.filmGridScale : catalogScale,
       filmColumns = film ? AppTokens.filmGridColumns : null;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) {
    final width = constraints.crossAxisExtent;
    final wide = width >= 600;
    final gap = wide ? 16.0 : 12.0;
    final target = (compact ? 108.0 : (wide ? 168.0 : 132.0)) * scale;
    final preferred = filmColumns == null
        ? ((width + gap) / (target + gap)).round()
        : wide
        ? (width / (390 / filmColumns! * scale)).round()
        : filmColumns!;
    final columns = preferred < (filmColumns ?? 1)
        ? (filmColumns ?? 1)
        : preferred;
    final tileWidth = (width - gap * (columns - 1)) / columns;
    final ratio = filmColumns != null && !wide ? 1.5 * scale : 1.5;
    return SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: columns,
      crossAxisSpacing: gap,
      mainAxisSpacing: wide ? 24 : 16,
      mainAxisExtent: tileWidth * ratio + caption,
    ).getLayout(constraints);
  }

  @override
  bool shouldRelayout(CatalogGrid oldDelegate) =>
      caption != oldDelegate.caption ||
      scale != oldDelegate.scale ||
      filmColumns != oldDelegate.filmColumns ||
      compact != oldDelegate.compact;
}

class CatalogPosterSkeleton extends StatelessWidget {
  const CatalogPosterSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Expanded(child: ShimmerBox(radius: AppRadius.md)),
      SizedBox(
        height: posterCaptionHeight(context),
        child: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(height: 8),
            FractionallySizedBox(
              widthFactor: .9,
              child: ShimmerBox(height: 12, radius: 4),
            ),
            SizedBox(height: 8),
            FractionallySizedBox(
              widthFactor: .6,
              child: ShimmerBox(height: 10, radius: 4),
            ),
          ],
        ),
      ),
    ],
  );
}

class CatalogSliverSkeleton extends StatelessWidget {
  final bool film;
  const CatalogSliverSkeleton({super.key, this.film = false});

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
    sliver: SliverGrid.builder(
      gridDelegate: CatalogGrid(context, film: film),
      itemCount: 16,
      itemBuilder: (_, __) => const CatalogPosterSkeleton(),
    ),
  );
}
