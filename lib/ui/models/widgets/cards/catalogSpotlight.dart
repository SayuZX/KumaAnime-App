import 'dart:async';

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/seasonal.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

double _spotlightHeight(BuildContext context, double width) {
  final wide = width >= 640;
  final scale = MediaQuery.textScalerOf(context);
  final base = wide
      ? (width * .29).clamp(224.0, 336.0)
      : (width * .62).clamp(188.0, 254.0);
  final caption = scale.scale(wide ? 30 : 22) * 2.3 + scale.scale(12) * 2.6;
  final header = SeasonalBannerDecoration.clearanceOf(context);
  final minimum = caption + header + 2 * AppSpacing.xs +
      (wide ? AppSpacing.xxxl : AppSpacing.lg);
  return base < minimum ? minimum : base;
}

class CatalogSpotlightSkeleton extends StatelessWidget {
  const CatalogSpotlightSkeleton({super.key});

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final gutter = AppSpacing.gutter(box.maxWidth);
      return Padding(
        padding: EdgeInsets.fromLTRB(gutter, 0, gutter, AppSpacing.lg),
        child: KumaShimmer(
          child: ShimmerBox(
            height: _spotlightHeight(context, box.maxWidth - gutter * 2),
            radius: AppRadius.lg,
          ),
        ),
      );
    },
  );
}

class CatalogCarousel extends StatefulWidget {
  final PageController controller;
  final int page;
  final int count;
  final ValueChanged<int> onPageChanged;
  final IndexedWidgetBuilder builder;
  final Duration? interval;
  final SeasonalBannerDecoration? decoration;
  final Widget? campaign;
  final double? gutter;

  const CatalogCarousel({
    super.key,
    required this.controller,
    required this.page,
    required this.count,
    required this.onPageChanged,
    required this.builder,
    this.interval,
    this.decoration,
    this.campaign,
    this.gutter,
  });

  @override
  State<CatalogCarousel> createState() => _CatalogCarouselState();
}

class _CatalogCarouselState extends State<CatalogCarousel>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _active = false;
  bool _focused = false;
  bool _hovered = false;
  bool _pressed = false;
  bool _foreground = true;
  bool _forward = true;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance;
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        !MediaQuery.accessibleNavigationOf(context) &&
        !MediaQuery.disableAnimationsOf(context);
    _schedule();
  }

  @override
  void didUpdateWidget(CatalogCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.count != widget.count ||
        oldWidget.page != widget.page ||
        oldWidget.interval != widget.interval) {
      _schedule();
    }
  }

  // Slivers in the cache area can still be mounted and ticking. Check their
  // actual position only when an advance is due, not on every scroll frame.
  bool get _visible {
    final box = context.findRenderObject() as RenderBox;
    final viewport = RenderAbstractViewport.maybeOf(box);
    if (viewport == null) return true;
    final center = box.localToGlobal(
      box.size.center(Offset.zero),
      ancestor: viewport,
    );
    return viewport.paintBounds.contains(center);
  }

  void _schedule() {
    _timer?.cancel();
    final interval = widget.interval;
    if (interval == null ||
        widget.count < 2 ||
        !_active ||
        !_foreground ||
        _focused ||
        _hovered ||
        _pressed ||
        AppAnimations.reduce) {
      return;
    }
    _timer = Timer(interval, () {
      if (widget.controller.hasClients &&
          !widget.controller.position.isScrollingNotifier.value &&
          !AppAnimations.reduce &&
          _visible) {
        if (widget.page >= widget.count - 1) _forward = false;
        if (widget.page == 0) _forward = true;
        _move(_forward ? 1 : -1);
      }
      _schedule();
    });
  }

  void _move(int step) {
    if (!widget.controller.hasClients) return;
    final next = (widget.page + step) % widget.count;
    if (AppAnimations.disabled(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        (next - widget.page).abs() > 1 ||
        AppAnimations.slow == Duration.zero) {
      widget.controller.jumpToPage(next);
    } else {
      widget.controller.animateToPage(
        next,
        duration: AppAnimations.slow,
        curve: AppAnimations.curve,
      );
    }
  }

  void _press(bool pressed) {
    _pressed = pressed;
    _schedule();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final gutter = widget.gutter ?? AppSpacing.gutter(box.maxWidth);
      final width = box.maxWidth - 2 * gutter;
      final multiple = widget.count > 1;
      final material = MaterialLocalizations.of(context);
      final desktop = switch (Theme.of(context).platform) {
        TargetPlatform.linux ||
        TargetPlatform.windows ||
        TargetPlatform.macOS => true,
        _ => false,
      };
      final showButtons =
          desktop ||
          width >= 640 ||
          MediaQuery.accessibleNavigationOf(context) ||
          MediaQuery.navigationModeOf(context) == NavigationMode.directional;
      return Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: MouseRegion(
          onEnter: (_) {
            _hovered = true;
            _schedule();
          },
          onExit: (_) {
            _hovered = false;
            _schedule();
          },
          child: Listener(
            onPointerDown: (_) => _press(true),
            onPointerCancel: (_) => _press(false),
            onPointerUp: (_) => _press(false),
            child: Focus(
              canRequestFocus: false,
              onFocusChange: (focused) {
                _focused = focused;
                _schedule();
              },
              child: Column(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.lg),
                    child: SizedBox(
                      height: _spotlightHeight(context, width),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          PageView.builder(
                            controller: widget.controller,
                            itemCount: widget.count,
                            onPageChanged: widget.onPageChanged,
                            itemBuilder: widget.builder,
                          ),
                          ?widget.decoration,
                          ?widget.campaign,
                          if (multiple && showButtons)
                            PositionedDirectional(
                              end: AppSpacing.xs,
                              top: AppSpacing.xs,
                              child: Row(
                                children: [
                                  _PageButton(
                                    tooltip: material.previousPageTooltip,
                                    forward: false,
                                    onTap: () => _move(-1),
                                  ),
                                  _PageButton(
                                    tooltip: material.nextPageTooltip,
                                    forward: true,
                                    onTap: () => _move(1),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (multiple)
                    _PageDots(count: widget.count, page: widget.page),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _PageButton extends StatelessWidget {
  const _PageButton({
    required this.forward,
    required this.tooltip,
    required this.onTap,
  });
  final bool forward;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final right = forward == (Directionality.of(context) == TextDirection.ltr);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      style: IconButton.styleFrom(
        minimumSize: const Size.square(AppSpacing.touchTarget),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.standard,
      ),
      icon: DecoratedBox(
        decoration: const BoxDecoration(
          color: Colors.black54,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.sm),
          child: AppIcon(
            right ? AppIcons.arrowRight01 : AppIcons.arrowLeft01,
            color: Colors.white,
            size: AppIconSize.sm,
          ),
        ),
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.page});
  final int count;
  final int page;

  @override
  Widget build(BuildContext context) {
    final current = page.clamp(0, count - 1);
    final palette = context.appColors;
    return SizedBox(
      height: AppSpacing.lg,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              width: count > 10 ? 4 : 5,
              height: count > 10 ? 4 : 5,
              decoration: BoxDecoration(
                color: i == current
                    ? palette.text
                    : palette.textSub.withValues(alpha: .4),
                shape: BoxShape.circle,
              ),
            ),
        ],
      ),
    );
  }
}

/// A portrait cover used in place of a wide backdrop needs its own clear
/// left edge. Fade it into the existing scrim, not behind the seasonal art.
class _PosterBackdrop extends StatelessWidget {
  const _PosterBackdrop({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheduler = SeasonalScheduler.maybeOf(context);
    if (scheduler == null) return child;
    return ValueListenableBuilder<SeasonalOccasion?>(
      valueListenable: scheduler.primary,
      child: child,
      builder: (context, primary, poster) {
        if (primary == null) return poster!;
        final edge = context.appColors.layerAlt;
        final inset = SeasonalBannerDecoration.clearanceOf(context);
        return ColoredBox(
          color: edge,
          child: Padding(
            padding: EdgeInsets.only(left: inset),
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [edge, edge.withValues(alpha: 0)],
                  stops: const [0, .25],
                ),
              ),
              child: poster,
            ),
          ),
        );
      },
    );
  }
}

class CatalogSpotlight extends StatelessWidget {
  final Widget artwork;
  final bool posterOnly;
  final String title;
  final String eyebrow;
  final String? rating;
  final List<String> details;
  final String action;
  final VoidCallback onOpen;
  final Widget? secondary;

  const CatalogSpotlight({
    super.key,
    required this.artwork,
    this.posterOnly = false,
    required this.title,
    required this.eyebrow,
    required this.action,
    required this.onOpen,
    this.rating,
    this.details = const [],
    this.secondary,
  });

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final wide = box.maxWidth >= 640;
      final inset = wide ? AppSpacing.xxxl : AppSpacing.lg;
      final type = context.appColors.typography;
      final meta = type.caption.copyWith(color: Colors.white, height: 1.25);
      final rtl = Directionality.of(context) == TextDirection.rtl;
      final caption = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                flex: 2,
                child: Text(
                  eyebrow,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: meta.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (rating?.isNotEmpty == true) ...[
                const SizedBox(width: AppSpacing.sm),
                const AppIcon(
                  AppIcons.star,
                  size: AppIconSize.xs,
                  color: Colors.white,
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    rating!,
                    semanticsLabel:
                        '${AppLocalizations.of(context).imRating}: $rating',
                    style: meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Flexible(
                child: Semantics(
                  header: true,
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: type.display.copyWith(
                      color: Colors.white,
                      fontSize: wide ? 30 : 22,
                      height: 1.12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              AppIcon(
                rtl ? AppIcons.arrowLeft01 : AppIcons.arrowRight01,
                size: AppIconSize.sm,
                color: Colors.white,
              ),
            ],
          ),
          if (details.isNotEmpty) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              details.join('  ·  '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: meta,
            ),
          ],
        ],
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            child: posterOnly ? _PosterBackdrop(child: artwork) : artwork,
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: wide
                    ? AlignmentDirectional.centerStart
                    : Alignment.topCenter,
                end: wide
                    ? AlignmentDirectional.centerEnd
                    : Alignment.bottomCenter,
                colors: wide
                    ? const [Colors.black87, Colors.black54, Colors.transparent]
                    : const [
                        Colors.transparent,
                        Colors.black54,
                        Colors.black87,
                      ],
                stops: wide ? const [0, .54, .88] : const [0, .32, 1],
              ),
            ),
          ),
          Material(
            type: MaterialType.transparency,
            child: Semantics(
              button: true,
              label: action,
              child: InkWell(
                onTap: onOpen,
                focusColor: Colors.white24,
                hoverColor: Colors.white10,
                child: Align(
                  alignment: AlignmentDirectional.bottomStart,
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      inset,
                      0,
                      inset + (secondary == null ? 0 : AppSpacing.touchTarget),
                      inset,
                    ),
                    child: FractionallySizedBox(
                      widthFactor: wide ? .56 : 1,
                      child: caption,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (secondary != null)
            PositionedDirectional(
              end: inset - AppSpacing.sm,
              bottom: inset - AppSpacing.xs,
              child: SizedBox.square(
                dimension: AppSpacing.touchTarget,
                child: secondary,
              ),
            ),
        ],
      );
    },
  );
}
