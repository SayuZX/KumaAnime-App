import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/emojiFontService.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';

export 'package:kumaanime/core/ui/animations/app_animations.dart';
export 'package:kumaanime/core/ui/spacing/nova_spacing.dart';
export 'package:kumaanime/core/ui/typography/nova_typography.dart';

/// Access for painters, routes and callbacks without a BuildContext.
/// A build method should prefer context.appColors to subscribe to theme changes.
abstract final class AppTokens {
  static bool get isDark => appTheme.isDark;
  static List<String> get emojiFallback =>
      EmojiFontService.instance.fallback ?? const [];

  static Color get accent => appTheme.accent;
  static Color get onAccent => appTheme.onAccent;
  static Color get background => appTheme.background;
  static Color get layer => appTheme.layer;
  static Color get sheet => appTheme.sheet;
  static Color get text => appTheme.text;
  static Color get textSub => appTheme.textSub;
  static Color get layerAlt => appTheme.layerAlt;
  static Color get stroke => appTheme.stroke;
  static Color get strokeStrong => appTheme.strokeStrong;
  static Color get accentSoft => appTheme.accentSoft;
  static Color get sky => appTheme.sky;
  static Color get iris => appTheme.iris;
  static Color get peach => appTheme.peach;
  static Color get accentBorder => appTheme.accentBorder;
  static Color get scrim => appTheme.scrim;
  static Color get success => appTheme.success;
  static Color get warning => appTheme.warning;
  static Color get danger => appTheme.danger;
  static Color get successSoft => appTheme.successSoft;
  static Color get warningSoft => appTheme.warningSoft;
  static Color get dangerSoft => appTheme.dangerSoft;
  static const Color overlayIcon = Colors.white;
  static Color tint(Color color) => appTheme.tint(color);

  static double get filmGridScale =>
      (currentUserSettings?.filmGridScale ?? 1.0).clamp(0.7, 1.4);
  static int get filmGridColumns =>
      (currentUserSettings?.filmGridColumns ?? 2).clamp(2, 4);

  static double get glassTranslucency =>
      (currentUserSettings?.navbarTranslucency ?? 1.0).clamp(0.0, 1.0);

  static bool get glassBlurEnabled =>
      !isLowBattery &&
      (currentUserSettings?.heroBlur ?? true) &&
      glassTranslucency > 0.05;

  static double get navBlurSigma =>
      glassBlurEnabled ? 8 * glassTranslucency : 0;
  static double get navFillAlpha =>
      glassBlurEnabled ? 1 - .08 * glassTranslucency : 1;

  static List<BoxShadow> shadow(int level) {
    if (level <= 0) return const [];
    if (level == 1) {
      return const [
        BoxShadow(
          color: Color(0x0c000000),
          blurRadius: 6,
          offset: Offset(0, 2),
        ),
      ];
    }
    return const [
      BoxShadow(color: Color(0x19000000), blurRadius: 16, offset: Offset(0, 4)),
    ];
  }
}
