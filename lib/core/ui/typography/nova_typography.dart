import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';

/// Compact, legible Nova typography scale:
/// - Body text: 12–14 sp (`bodyBase = 14`, `bodySubBase = 13`, `captionBase = 12`)
/// - Section titles: 16–19 sp (`subtitleBase = 16.5`, `titleBase = 18.5`)
/// - Display headers: compact 24 sp
abstract final class AppTypography {
  static const families = [
    'NotoSans',
    'Rubik',
    'Poppins',
    'Inter',
    'OpenSans',
    'NunitoSans',
  ];

  static const TextStyle displayBase = TextStyle(
    fontSize: 24,
    letterSpacing: -0.6,
    fontWeight: FontWeight.w700,
    height: 1.15,
  );
  static const TextStyle titleBase = TextStyle(
    fontSize: 18.5,
    letterSpacing: -0.35,
    fontWeight: FontWeight.w700,
    height: 1.2,
  );
  static const TextStyle subtitleBase = TextStyle(
    fontSize: 16.5,
    letterSpacing: -0.2,
    fontWeight: FontWeight.w600,
    height: 1.25,
  );
  static const TextStyle bodyBase = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w400,
    height: 1.38,
  );
  static const TextStyle bodyStrongBase = TextStyle(
    fontSize: 14,
    fontWeight: FontWeight.w600,
    height: 1.35,
  );
  static const TextStyle bodySubBase = TextStyle(
    fontSize: 13,
    fontWeight: FontWeight.w400,
    height: 1.4,
  );
  static const TextStyle captionBase = TextStyle(
    fontSize: 12,
    fontWeight: FontWeight.w500,
    height: 1.28,
  );
  static const TextStyle overlineBase = TextStyle(
    fontSize: 11,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.9,
  );

  static TextStyle get display => appTheme.typography.display;
  static TextStyle get title => appTheme.typography.title;
  static TextStyle get subtitle => appTheme.typography.subtitle;
  static TextStyle get body => appTheme.typography.body;
  static TextStyle get bodyStrong => appTheme.typography.bodyStrong;
  static TextStyle get bodySub => appTheme.typography.bodySub;
  static TextStyle get caption => appTheme.typography.caption;
  static TextStyle get overline => appTheme.typography.overline;
}

/// Shared by the Material text theme and widgets outside of a DefaultTextStyle.
class AppTextStyles {
  AppTextStyles(Color text, Color muted)
    : material = TextTheme(
        headlineLarge: AppTypography.displayBase.copyWith(color: text),
        titleLarge: AppTypography.titleBase.copyWith(color: text),
        titleMedium: AppTypography.subtitleBase.copyWith(color: text),
        bodyLarge: AppTypography.bodyBase.copyWith(color: text),
        labelLarge: AppTypography.bodyStrongBase.copyWith(color: text),
        bodyMedium: AppTypography.bodySubBase.copyWith(color: muted),
        bodySmall: AppTypography.captionBase.copyWith(color: muted),
        labelSmall: AppTypography.overlineBase.copyWith(color: muted),
      );

  final TextTheme material;
  TextStyle get display => material.headlineLarge!;
  TextStyle get title => material.titleLarge!;
  TextStyle get subtitle => material.titleMedium!;
  TextStyle get body => material.bodyLarge!;
  TextStyle get bodyStrong => material.labelLarge!;
  TextStyle get bodySub => material.bodyMedium!;
  TextStyle get caption => material.bodySmall!;
  TextStyle get overline => material.labelSmall!;
}
