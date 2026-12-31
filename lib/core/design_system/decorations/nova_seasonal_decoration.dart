import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'event_decoration.dart';
import 'event_ornament.dart';

/// A Home banner must opt in. There is no default placement for other routes.
class NovaSeasonalDecoration extends StatelessWidget {
  const NovaSeasonalDecoration({super.key, required this.placement});

  final NovaBannerPlacement placement;
  static const _mobile = AssetImage('assets/img/Nova-2027-Mobile.webp');
  static const _aspect = 288 / 108;
  static const _minWidth = 72.0;
  static const _maxWidth = 88.0;
  static const _minMargin = AppSpacing.itemLoose;
  static const _maxMargin = AppSpacing.md;

  static Widget overlay(Widget child, {required NovaBannerPlacement placement}) => Stack(
    fit: StackFit.passthrough,
    children: [child, NovaSeasonalDecoration(placement: placement)],
  );

  @override
  Widget build(BuildContext context) {
    final event = context.eventDecoration;
    if (event == null || !event.banners.contains(placement)) {
      return const Positioned(left: 0, top: 0, child: SizedBox.shrink());
    }
    final width = (MediaQuery.sizeOf(context).width * .2).clamp(
      _minWidth,
      _maxWidth,
    );
    final margin = width < 80 ? _minMargin : _maxMargin;
    final provider = event.bannerOnly
        ? _mobile
        : fluentImageProvider(event.artwork?.toString());
    final art = IgnorePointer(
      child: RepaintBoundary(
        child: SizedBox(
          width: width,
          height: width / _aspect,
          child: provider == null
              ? Center(child: NovaEventOrnament(event: event))
              : _SeasonalImage(provider: provider),
        ),
      ),
    );
    return Positioned(left: margin, top: margin, child: art);
  }
}

class _SeasonalImage extends StatefulWidget {
  const _SeasonalImage({required this.provider});
  final ImageProvider provider;

  @override
  State<_SeasonalImage> createState() => _SeasonalImageState();
}

class _SeasonalImageState extends State<_SeasonalImage> {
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
    final animate =
        context.animateEvent &&
        !AppAnimations.disabled(context) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    // Flutter Image retains a still and detaches its multiframe stream listener
    // when TickerMode is disabled. All banners share the same ImageCache key.
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: _visibilityChanged,
      child: TickerMode(
        enabled: animate && _visible,
        child: Image(
          image: widget.provider,
          fit: BoxFit.contain,
          excludeFromSemantics: true,
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
