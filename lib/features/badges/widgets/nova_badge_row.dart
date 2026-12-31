import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';

import '../animations/badge_reveal.dart';
import '../controllers/badge_controller.dart';
import '../data/badge_registry.dart';
import 'nova_badge.dart';

class NovaBadgeRow extends StatelessWidget {
  const NovaBadgeRow({
    super.key,
    required this.uid,
    this.size = 20,
    this.maxBadges = BadgeRegistry.maxFeaturedBadges,
    this.verified = false,
    this.reveal = false,
    this.controller,
  }) : assert(size > 0);

  final String uid;
  final double size;
  final int maxBadges;
  final bool verified, reveal;
  final BadgeController? controller;

  static const _verification = 'nova_profile_verified';

  @override
  Widget build(BuildContext context) {
    if (maxBadges <= 0) return const SizedBox.shrink();
    if (uid.isEmpty) return _row(const []);
    return ValueListenableBuilder<List<String>>(
      valueListenable: (controller ?? BadgeController.instance).watchRow(uid),
      builder: (_, ids, _) => _row(ids),
    );
  }

  Widget _row(List<String> equipped) {
    if (!verified && equipped.isEmpty) return const SizedBox.shrink();
    // A full profile has room for verification in addition to all five picks.
    final fullProfile = verified && size >= 20 &&
        maxBadges >= BadgeRegistry.maxFeaturedBadges;
    final limit = fullProfile
        ? BadgeRegistry.maxFeaturedBadges + 1
        : math.min(maxBadges, BadgeRegistry.maxFeaturedBadges);
    final ids = <String>[if (verified) _verification];
    for (final id in equipped) {
      if (ids.length >= limit) break;
      final canonical = BadgeRegistry.canonicalId(id);
      if (!ids.contains(canonical)) ids.add(canonical);
    }
    final strip = _StripMetrics(size, ids.length);
    return _IntrinsicStrip(
      metrics: strip,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = strip.visible(constraints.maxWidth);
          if (count == 0) return const SizedBox.shrink();
          final animated = !reveal
              ? 0
              : switch (NChatPerformance.effectsTier(context)) {
                  NChatTier.lite => 0,
                  NChatTier.balanced => 1,
                  NChatTier.high => count,
                };
          return Row(
            mainAxisSize: MainAxisSize.min,
            spacing: _StripMetrics.gap,
            children: [
              for (var i = 0; i < count; i++)
                NovaBadge(
                  key: ValueKey(ids[i]),
                  id: ids[i],
                  size: size,
                  verified: verified && i == 0,
                  motion: i < animated ? BadgeMotion.profile : BadgeMotion.still,
                ),
            ],
          );
        },
      ),
    );
  }
}

class _StripMetrics {
  const _StripMetrics(this.side, this.count);

  final double side;
  final int count;
  static const gap = 2.0;

  double width(int items) => items == 0 ? 0 : items * (side + gap) - gap;
  int visible(double space) => space >= width(count)
      ? count
      : ((space + gap) / (side + gap)).floor();
}

// NChat measures bubbles with IntrinsicWidth. Measure the strip without
// asking LayoutBuilder to instantiate (or fetch) any off-screen thumbnails.
class _IntrinsicStrip extends SingleChildRenderObjectWidget {
  const _IntrinsicStrip({required this.metrics, required super.child});

  final _StripMetrics metrics;

  @override
  _StripBox createRenderObject(BuildContext context) => _StripBox(metrics);

  @override
  void updateRenderObject(BuildContext context, _StripBox renderObject) {
    renderObject.metrics = metrics;
  }
}

class _StripBox extends RenderProxyBox {
  _StripBox(this._metrics);

  _StripMetrics _metrics;

  set metrics(_StripMetrics next) {
    if (next.side == _metrics.side && next.count == _metrics.count) return;
    _metrics = next;
    markNeedsLayout();
  }

  @override
  double computeMinIntrinsicWidth(double height) => _metrics.side;

  @override
  double computeMaxIntrinsicWidth(double height) =>
      _metrics.width(_metrics.count);

  @override
  double computeMinIntrinsicHeight(double width) =>
      width < _metrics.side ? 0 : _metrics.side;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    return constraints.constrain(Size(
      _metrics.width(_metrics.visible(width)),
      computeMinIntrinsicHeight(width),
    ));
  }

  @override
  double? computeDryBaseline(BoxConstraints constraints, TextBaseline baseline) =>
      null;
}
