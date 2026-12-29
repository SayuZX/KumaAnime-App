import 'package:material_ui/material_ui.dart';

/// Compact, OpenTune-proportioned spacing, radii, and control dimensions.
///
/// Reference targets:
/// - Capsule navbar: 56–64 dp, outside safe area insets
/// - Card radius: 14–20 dp (`AppRadius.md = 14`, `lg = 16`, `xl = 20`)
/// - Card padding: 10–14 dp (`cardPadding = 12`)
/// - Screen padding: 14–18 dp (`screenPadding = 16`, compact `14`)
/// - Section spacing: 14–20 dp (`sectionGap = 16`)
/// - Item spacing: 6–10 dp (`itemGap = 8`, tight `6`)
/// - Button visual height: 38–46 dp (`buttonHeight = 42`, accessible hit >= 48)
abstract final class AppSpacing {
  /// Minimum accessible tap target per Material & WCAG guidelines.
  static const double touchTarget = 48;

  /// Compact visual button heights (padded to [touchTarget] hit area).
  static const double buttonCompact = 38;
  static const double buttonHeight = 42;
  static const double buttonLarge = 46;

  /// Floating capsule navigation bar & rail proportions.
  static const double navBarHeight = 56;
  static const double navBarHeightCompact = 48;
  static const double navRailWidth = 58;
  static const double navBottomGap = 8;

  /// Atomic spacing scale.
  static const double xs = 4;
  static const double itemTight = 6;
  static const double sm = 8;
  static const double itemGap = 8;
  static const double itemLoose = 10;
  static const double md = 12;
  static const double cardPadding = 12;
  static const double screenCompact = 14;
  static const double lg = 16;
  static const double sectionGap = 16;
  static const double screenWide = 18;
  static const double xl = 16;
  static const double xxl = 20;
  static const double xxxl = 24;

  static const EdgeInsets cardInsets = EdgeInsets.all(cardPadding);
  static const EdgeInsets cardInsetsCompact = EdgeInsets.all(itemLoose);
  static const EdgeInsets cardInsetsRoomy = EdgeInsets.all(screenCompact);

  static double gutter(double width) => width >= 1024
      ? xxxl
      : width >= 600
      ? screenWide
      : width < 360
      ? screenCompact
      : lg;
}

abstract final class AppRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 16;
  static const double xl = 20;
  static const double pill = 999;
}
