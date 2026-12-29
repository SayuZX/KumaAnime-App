import 'package:material_ui/material_ui.dart';

/// Layout uses a 4 dp grid. Glyphs and hit targets have independent sizes.
abstract final class AppSpacing {
  /// Minimum accessible tap target per Material & WCAG guidelines.
  static const double touchTarget = 48;

  /// Compact visual button heights (padded to [touchTarget] hit area).
  static const double buttonCompact = 36;
  static const double buttonHeight = 40;
  static const double buttonLarge = 44;

  /// Floating capsule navigation bar & rail proportions.
  static const double navBarHeight = 56;
  static const double navBarHeightCompact = 48;
  static const double navRailWidth = 60;
  static const double navBottomGap = 8;

  /// Atomic spacing scale.
  static const double xs = 4;
  static const double itemTight = 6;
  static const double sm = 8;
  static const double itemGap = 8;
  static const double itemLoose = 10;
  static const double md = 12;
  static const double cardPadding = 16;
  static const double screenCompact = 16;
  static const double lg = 16;
  static const double sectionGap = 20;
  static const double screenWide = 20;
  static const double xl = 16;
  static const double xxl = 20;
  static const double xxxl = 24;
  static const double largeGap = 32;

  static const EdgeInsets cardInsets = EdgeInsets.all(cardPadding);
  static const EdgeInsets cardInsetsCompact = EdgeInsets.all(md);
  static const EdgeInsets cardInsetsRoomy = EdgeInsets.all(xxl);

  static double gutter(double width) =>
      width >= 600 ? screenWide : screenCompact;
}

abstract final class AppRadius {
  static const double sm = 10;
  static const double md = 14;
  static const double lg = 16;
  static const double xl = 20;
  static const double sheet = 24;
  static const double pill = 999;
}
