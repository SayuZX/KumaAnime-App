import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../models/seasonal_calendar.dart';
import '../services/seasonal_scheduler.dart';
import 'nova_day_badge.dart';

/// Opt in at the Home or Explore banner, never on a shared poster or card.
class SeasonalBannerDecoration extends StatelessWidget {
  const SeasonalBannerDecoration({super.key});

  static const inset = AppSpacing.sm;
  static double sizeOf(BuildContext context) =>
      (MediaQuery.sizeOf(context).width * .14).clamp(48.0, 64.0);

  static double clearanceOf(BuildContext context) =>
      inset + sizeOf(context) + AppSpacing.sm;

  static Widget overlay(Widget child) => Stack(
    fit: StackFit.passthrough,
    children: [child, const SeasonalBannerDecoration()],
  );

  @override
  Widget build(BuildContext context) {
    final scheduler = SeasonalScheduler.maybeOf(context);
    return Positioned(
      left: inset,
      top: inset,
      child: scheduler == null
          ? const SizedBox.shrink()
          : ValueListenableBuilder<SeasonalOccasion?>(
              valueListenable: scheduler.primary,
              builder: (context, primary, _) {
                if (primary == null) return const SizedBox.shrink();
                return IgnorePointer(
                  child: _BannerBadge(scheduler: scheduler, primary: primary),
                );
              },
            ),
    );
  }
}

class _BannerBadge extends StatefulWidget {
  const _BannerBadge({required this.scheduler, required this.primary});
  final SeasonalScheduler scheduler;
  final SeasonalOccasion primary;

  @override
  State<_BannerBadge> createState() => _BannerBadgeState();
}

class _BannerBadgeState extends State<_BannerBadge> {
  final _visibilityKey = UniqueKey();
  bool _visible = false;

  void _visibilityChanged(VisibilityInfo info) {
    final visible = !info.visibleBounds.isEmpty;
    if (mounted && visible != _visible) setState(() => _visible = visible);
  }

  @override
  void dispose() {
    VisibilityDetectorController.instance.forget(_visibilityKey);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = SeasonalBannerDecoration.sizeOf(context);
    final scheduler = widget.scheduler;
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _visibilityChanged,
      child: RepaintBoundary(
        child: ValueListenableBuilder<bool>(
          valueListenable: scheduler.animate,
          builder: (context, animate, _) {
            final play =
                animate &&
                _visible &&
                scheduler.visible &&
                NChatPerformance.active(context) &&
                NChatPerformance.watch(context) != NChatTier.lite &&
                !AppAnimations.disabled(context) &&
                !MediaQuery.highContrastOf(context) &&
                !MediaQuery.accessibleNavigationOf(context) &&
                (ModalRoute.isCurrentOf(context) ?? true);
            return TickerMode(
              enabled: play,
              // Hidden and reduced-motion banners don't subscribe to rotation.
              child: play
                  ? _rotatingBadge(size)
                  : NovaDayBadge(occasion: widget.primary, size: size),
            );
          },
        ),
      ),
    );
  }

  Widget _rotatingBadge(double size) {
    return ValueListenableBuilder<SeasonalOccasion?>(
      valueListenable: widget.scheduler.current,
      builder: (context, occasion, _) => AnimatedSwitcher(
        duration: AppAnimations.slow,
        switchInCurve: Curves.easeInOut,
        switchOutCurve: Curves.easeInOut,
        child: occasion == null
            ? null
            : NovaDayBadge(
                key: ValueKey(occasion.id),
                occasion: occasion,
                size: size,
                animate: true,
              ),
      ),
    );
  }
}
