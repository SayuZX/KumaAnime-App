import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/spacing/nova_spacing.dart';

enum NovaBreakpoint { compact, medium, expanded }

/// Centralized responsive layout metrics for portrait, landscape fullscreen,
/// foldable, tablet, and desktop viewports.
abstract final class NovaResponsive {
  static const double mediumWidth = 600;
  static const double expandedWidth = 960;

  static NovaBreakpoint of(BuildContext context) =>
      fromWidth(MediaQuery.sizeOf(context).width);

  static NovaBreakpoint fromWidth(double width) {
    if (width >= expandedWidth) return NovaBreakpoint.expanded;
    if (width >= mediumWidth) return NovaBreakpoint.medium;
    return NovaBreakpoint.compact;
  }

  /// True when the viewport is in landscape orientation with enough width to
  /// prefer a side navigation rail and multi-column content over bottom chrome.
  static bool isLandscape(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height && size.width >= 560;
  }

  /// True when a floating side rail should replace the bottom capsule navbar.
  static bool useSideRail(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width > size.height && size.width >= 600 && size.height < 760;
  }

  static double screenPadding(BuildContext context) =>
      AppSpacing.gutter(MediaQuery.sizeOf(context).width);

  static double cardPadding(BuildContext context) {
    final w = MediaQuery.sizeOf(context).width;
    if (w < 360) return AppSpacing.itemLoose;
    if (w >= expandedWidth) return AppSpacing.screenCompact;
    return AppSpacing.cardPadding;
  }

  static int gridColumns(
    double width, {
    double minTileWidth = 148,
    int minColumns = 2,
    int maxColumns = 6,
  }) => (width / minTileWidth).floor().clamp(minColumns, maxColumns);

  // In an extended Scaffold the system padding already includes the dock.
  static double floatingPlayerClearance(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final text = scaler.scale(14) * 1.35 + scaler.scale(12) * 1.28;
    final player = (text + AppSpacing.sm).clamp(64.0, double.infinity);
    return player +
        AppSpacing.xxxl +
        (useSideRail(context) ? AppSpacing.navBottomGap : 0);
  }

  /// Clearance at the bottom of scrollable pages so content scrolls past
  /// the compact floating capsule navbar and mini-player/resume bar.
  static double shellBottomClearance(
    BuildContext context, {
    bool hasFloatingBar = true,
  }) {
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    if (useSideRail(context)) {
      return safeBottom + (hasFloatingBar ? 84 : 24);
    }
    return safeBottom +
        AppSpacing.navBarHeight +
        AppSpacing.navBottomGap +
        (hasFloatingBar ? 82 : 24);
  }
}
