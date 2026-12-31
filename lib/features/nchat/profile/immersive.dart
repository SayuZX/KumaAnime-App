import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:intl/intl.dart' show NumberFormat;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_avatar_decoration.dart'
    show AvatarPhoto;
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/profile/nova_banner_art.dart';
import 'package:kumaanime/features/profile/nova_banner_generator.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

part 'space_header.dart';

/// Only the art bleeds beyond the reading column. All pages use the same
/// geometry for the cover, overlap, system insets and toolbar transition.
abstract final class NovaProfileMetrics {
  static const contentWidth = 720.0;
  static const _maxCover = AppSpacing.touchTarget * 8;
  static const bannerAspect = 2.5;
  // The gallery composes the transparent layers on one portrait stage, even
  // when a layer uses a narrower texture or double the pixel density.
  static const effectAspect = 450 / 880;
  static const _parallax = .14;
  static const _avatarShrink = .34;
  static const _viewportLimit = .44;
  static const _collapseThreshold = .65;

  static double toolbar(BuildContext context) {
    final style = context.appColors.typography.title;
    final lineHeight =
        MediaQuery.textScalerOf(context).scale(style.fontSize!) *
        (style.height ?? 1);
    return MediaQuery.paddingOf(context).top +
        math.max(kToolbarHeight, lineHeight);
  }

  static double diameter(double width) => (width / 4).clamp(
    AppSpacing.touchTarget + AppSpacing.largeGap,
    AppSpacing.touchTarget * 2 + AppSpacing.lg,
  );

  static double cover(BuildContext context, double width) {
    final min = toolbar(context) + diameter(width) / 2 + AppSpacing.lg;
    final max = math.max(
      min,
      math.min(MediaQuery.sizeOf(context).height * _viewportLimit, _maxCover),
    );
    return (width / bannerAspect).clamp(min, max);
  }

  static double margin(BuildContext context, double width) {
    final safe = MediaQuery.paddingOf(context);
    return math.max(
      (width - contentWidth) / 2,
      math.max(safe.left, safe.right),
    );
  }

  static double inset(BuildContext context, double width) =>
      margin(context, width) + AppSpacing.gutter(width);

  static bool reduced(BuildContext context) =>
      AppAnimations.disabled(context) ||
      NChatTokens.reduceMotion ||
      NChatPerformance.effectsTier(context) == NChatTier.lite;
}

/// Tab contents can arrive after an access or media request. Restore deep
/// offsets as the destination grows, unless the reader has already scrolled.
class NovaProfileScroll<T extends Object> extends ScrollController {
  final _offsets = <T, double>{};
  double? _pending;
  double pinnedOffset = 0;

  bool visited(T tab) => _offsets.containsKey(tab);

  void switchTo(T previous, T next) {
    final current = offset.clamp(0.0, position.maxScrollExtent);
    _offsets[previous] = current;
    final target = _offsets.putIfAbsent(
      next,
      () => math.min(current, pinnedOffset),
    );
    _pending = target;
    if (target <= position.maxScrollExtent && target != offset) jumpTo(target);
    WidgetsBinding.instance.addPostFrameCallback((_) => _restore());
  }

  void _restore() {
    final target = _pending;
    if (target == null || !hasClients) return;
    final end = position.maxScrollExtent;
    if (end >= target) _pending = null;
    final next = math.min(target, end);
    if (offset != next) jumpTo(next);
  }

  Widget track(Widget child) => NotificationListener<ScrollMetricsNotification>(
    onNotification: (event) {
      if (event.depth == 0 && _pending != null) _restore();
      return false;
    },
    child: NotificationListener<UserScrollNotification>(
      onNotification: (event) {
        if (event.depth == 0) _pending = null;
        return false;
      },
      child: child,
    ),
  );
}

class NovaBannerGradient extends StatelessWidget {
  const NovaBannerGradient({super.key, required this.height, this.edgeColor});
  final double height;
  final Color? edgeColor;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final top = palette.scrim;
    final bottom = edgeColor ?? palette.background;
    final titleCenter =
        ((MediaQuery.paddingOf(context).top +
                    NovaProfileMetrics.toolbar(context)) /
                (2 * height))
            .clamp(.10, .40);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: [0, titleCenter, titleCenter + .20, .64, .74, .84, .94, .99],
          colors: [
            top.withValues(alpha: .56),
            top.withValues(alpha: .36),
            top.withValues(alpha: 0),
            bottom.withValues(alpha: 0),
            bottom.withValues(alpha: .09),
            bottom.withValues(alpha: .42),
            bottom.withValues(alpha: .88),
            bottom,
          ],
        ),
      ),
    );
  }
}

class NovaProfileBanner extends StatelessWidget {
  const NovaProfileBanner({
    super.key,
    required this.image,
    required this.label,
    required this.accent,
    required this.tint,
    this.edgeColor,
    this.fallback,
    this.focalPoint = Alignment.center,
    this.heroTag,
    this.onTap,
    this.motion = true,
  });

  final ImageProvider? image;
  final String label;
  final Color accent, tint;
  final Color? edgeColor;
  final Widget? fallback;
  final Alignment focalPoint;
  final Object? heroTag;
  final VoidCallback? onTap;
  final bool motion;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final height = NovaProfileMetrics.cover(context, width);
      final animate = motion && !NovaProfileMetrics.reduced(context);
      final active = NChatPerformance.active(context);
      final position = animate && active
          ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
          : null;
      final provider = image;
      final artwork = RepaintBoundary(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: AlignmentDirectional.topStart,
              end: AlignmentDirectional.bottomEnd,
              colors: [
                Color.alphaBlend(accent.withValues(alpha: .45), tint),
                tint,
              ],
            ),
          ),
          child: TickerMode(
            enabled: active && animate,
            child: NovaBannerArt(
              image: provider,
              alignment: focalPoint,
              fallback: fallback,
            ),
          ),
        ),
      );
      final art = animate && heroTag != null && provider != null
          ? Hero(tag: heroTag!, child: artwork)
          : artwork;
      return Semantics(
        label: label,
        button: onTap != null,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                if (position == null)
                  art
                else
                  ClipRect(
                    child: ListenableBuilder(
                      listenable: position,
                      child: art,
                      builder: (_, child) => Transform.translate(
                        offset: Offset(
                          0,
                          position.pixels.clamp(0.0, height) *
                              NovaProfileMetrics._parallax,
                        ),
                        child: child,
                      ),
                    ),
                  ),
                // Cover fractional image edges even during a subpixel scroll.
                Positioned.fill(
                  bottom: -1 / MediaQuery.devicePixelRatioOf(context),
                  child: IgnorePointer(
                    child: NovaBannerGradient(height: height, edgeColor: edgeColor),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class NovaAvatarOverlay extends StatelessWidget {
  const NovaAvatarOverlay({
    super.key,
    required this.label,
    required this.child,
    this.onTap,
    this.motion = true,
    this.bordered = false,
  });

  final String label;
  final Widget child;
  final VoidCallback? onTap;
  final bool motion;
  final bool bordered;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    button: onTap != null,
    child: GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.all(AppSpacing.xs),
        decoration: bordered
            ? BoxDecoration(
                shape: BoxShape.circle,
                color: context.appColors.background,
              )
            : null,
        child: child,
      ),
    ),
  );
}

/// Preserves the complete decoration canvas. Only the banner pixels are
/// clipped, never the avatar frame, presence dot, controls or their shadows.
class NovaProfileHeader extends StatelessWidget {
  const NovaProfileHeader({
    super.key,
    required this.banner,
    required this.avatar,
    required this.child,
    this.centered = false,
    this.trailing,
    this.coverAction,
  });

  final NovaProfileBanner banner;
  final NovaAvatarOverlay avatar;
  final Widget child;
  final bool centered;
  final Widget? trailing, coverAction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth;
      final inset = NovaProfileMetrics.inset(context, width);
      final height = NovaProfileMetrics.cover(context, width);
      final diameter = NovaProfileMetrics.diameter(width);
      final radius = diameter / 2 + AppSpacing.xs;
      final collapse = height - NovaProfileMetrics.toolbar(context);
      final position = avatar.motion &&
              !NovaProfileMetrics.reduced(context) &&
              NChatPerformance.active(context)
          ? Scrollable.maybeOf(context, axis: Axis.vertical)?.position
          : null;
      final edge = banner.edgeColor;
      final body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Padding(
                padding: EdgeInsets.only(bottom: radius),
                child: banner,
              ),
              if (coverAction != null)
                PositionedDirectional(
                  end: inset,
                  bottom: radius + AppSpacing.sm,
                  child: coverAction!,
                ),
              if (trailing != null)
                Padding(
                  padding: EdgeInsetsDirectional.fromSTEB(
                    inset + diameter + AppSpacing.md,
                    height + AppSpacing.xs,
                    inset,
                    0,
                  ),
                  child: trailing,
                ),
              PositionedDirectional(
                start: centered ? width / 2 - radius : inset - AppSpacing.xs,
                top: height - radius,
                child: position == null
                    ? avatar
                    : ListenableBuilder(
                        listenable: position,
                        child: avatar,
                        builder: (_, child) {
                          final t = (position.pixels / collapse).clamp(
                            0.0,
                            1.0,
                          );
                          return Transform.scale(
                            scale: 1 - NovaProfileMetrics._avatarShrink * t,
                            child: child,
                          );
                        },
                      ),
              ),
            ],
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              inset,
              AppSpacing.sm,
              inset,
              AppSpacing.sm,
            ),
            child: child,
          ),
        ],
      );
      if (edge == null) return body;
      return Stack(
        fit: StackFit.passthrough,
        children: [
          Positioned.fill(
            top: height,
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    edge,
                    context.appColors.tint(banner.accent),
                    context.appColors.background,
                  ],
                ),
              ),
            ),
          ),
          body,
        ],
      );
    },
  );
}

class NovaProfileAction extends StatelessWidget {
  const NovaProfileAction({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    shape: const CircleBorder(),
    color: context.appColors.layer.withValues(
      alpha: context.appColors.isDark ? .54 : .78,
    ),
    child: child,
  );
}

/// A zero-layout-extent pinned toolbar leaves the art flush with the viewport
/// while reporting its obstruction to the next pinned sliver (the tab strip).
class NovaCollapsibleAppBar extends StatefulWidget {
  const NovaCollapsibleAppBar({
    super.key,
    required this.title,
    this.expandedTitle,
    this.showBack = true,
    this.actions = const [],
  });

  final String title;
  final String? expandedTitle;
  final bool showBack;
  final List<Widget> actions;

  @override
  State<NovaCollapsibleAppBar> createState() => _NovaCollapsibleAppBarState();
}

class _NovaCollapsibleAppBarState extends State<NovaCollapsibleAppBar> {
  final _overlap = SliverOverlapAbsorberHandle();

  @override
  void dispose() {
    _overlap.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final reduced = NovaProfileMetrics.reduced(context);
    final toolbar = NovaProfileMetrics.toolbar(context);
    final contentHeight = toolbar - MediaQuery.paddingOf(context).top;
    final leading = widget.showBack
        ? AppIconButton(
            icon: Directionality.of(context) == TextDirection.rtl
                ? NovaIcons.chevronRight
                : NovaIcons.chevronLeft,
            tooltip: MaterialLocalizations.of(context).backButtonTooltip,
            onPressed: () => Navigator.maybePop(context),
          )
        : null;
    return SliverOverlapAbsorber(
      handle: _overlap,
      sliver: SliverLayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.crossAxisExtent;
          final height = NovaProfileMetrics.cover(context, width);
          final distance = height - toolbar;
          final t = (constraints.scrollOffset / distance).clamp(0.0, 1.0);
          const threshold = NovaProfileMetrics._collapseThreshold;
          final compact = t >= threshold;
          final opacity = reduced
              ? (compact ? 1.0 : 0.0)
              : Curves.easeInOut.transform(t);
          final title = compact ? widget.title : widget.expandedTitle;
          final textOpacity = reduced || widget.expandedTitle == widget.title
              ? 1.0
              : ((t - threshold).abs() / (1 - threshold)).clamp(0.0, 1.0);
          final overlay = compact && !palette.isDark
              ? SystemUiOverlayStyle.dark
              : SystemUiOverlayStyle.light;
          final background = palette.background.withValues(alpha: opacity);
          return PinnedHeaderSliver(
            child: AnnotatedRegion<SystemUiOverlayStyle>(
              value: overlay.copyWith(statusBarColor: Colors.transparent),
              child: ColoredBox(
                color: background,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.sm,
                    ),
                    child: SizedBox(
                      height: contentHeight,
                      child: Row(
                        spacing: AppSpacing.sm,
                        children: [
                          if (leading != null)
                            NovaProfileAction(child: leading),
                          Expanded(
                            child: title == null || title.isEmpty
                                ? const SizedBox.shrink()
                                : Semantics(
                                    header: true,
                                    child: Opacity(
                                      opacity: textOpacity,
                                      child: Text(
                                        title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: palette.typography.title
                                            .copyWith(
                                              color: compact
                                                  ? palette.text
                                                  : AppTokens.overlayIcon,
                                              shadows: compact
                                                  ? null
                                                  : [
                                                      Shadow(
                                                        color: palette.scrim
                                                            .withValues(
                                                              alpha: .8,
                                                            ),
                                                        blurRadius:
                                                            AppSpacing.sm,
                                                      ),
                                                    ],
                                            ),
                                      ),
                                    ),
                                  ),
                          ),
                          for (final action in widget.actions)
                            NovaProfileAction(child: action),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
