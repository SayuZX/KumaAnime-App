import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/theme/nova_palette.dart';
import 'package:kumaanime/core/ui/typography/nova_typography.dart';

/// Material surfaces and Nova-specific roles share one immutable palette.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  AppColors._({
    required this.scheme,
    required this.success,
    required this.warning,
    required this.sky,
    required this.iris,
    required this.peach,
  });

  static const novaLight = NovaPalette.lightAccent;
  static const novaDark = NovaPalette.darkAccent;

  static final light = AppColors.create(brightness: Brightness.light);
  static final dark = AppColors.create(brightness: Brightness.dark);
  static final amoled = AppColors.create(
    brightness: Brightness.dark,
    pureBlack: true,
  );

  final ColorScheme scheme;
  final Color success;
  final Color warning;
  final Color sky;
  final Color iris;
  final Color peach;
  late final AppTextStyles typography = AppTextStyles(text, textSub);

  bool get isDark => scheme.brightness == Brightness.dark;
  bool get isAmoled => isDark && background == Colors.black;
  Color get background => scheme.surface;
  Color get layer => scheme.surfaceContainer;
  Color get layerAlt => scheme.surfaceContainerLow;
  Color get sheet => scheme.surfaceContainerHigh;
  Color get interactive => scheme.surfaceContainerHighest;
  Color get selected => scheme.primaryContainer;
  Color get secondary => scheme.secondary;
  Color get divider => hairline;
  Color get disabled => text.withValues(alpha: .42);
  late final Color muted = _readable(
    Color.lerp(textSub, layer, .18)!,
    interactive,
    layer,
    isDark,
    selected: selected,
  );
  Color get text => scheme.onSurface;
  Color get textSub => scheme.onSurfaceVariant;
  Color get accent => scheme.primary;
  Color get onAccent => scheme.onPrimary;
  Color get stroke => scheme.outlineVariant;
  Color get strokeStrong => scheme.outline;
  Color get danger => scheme.error;
  Color get scrim => scheme.scrim;
  Color get accentSoft => scheme.primaryContainer;
  Color get accentBorder =>
      Color.alphaBlend(accent.withValues(alpha: .65), layer);
  Color get dangerSoft => scheme.errorContainer;
  Color get warningSoft => tint(warning);
  Color get successSoft => tint(success);

  Color get hairline => text.withValues(alpha: isDark ? .09 : .08);

  Color tint(Color color) => _container(color, layer, isDark);

  Color surface({Color? color, bool elevated = false}) {
    final base = elevated ? sheet : layer;
    if (color == null) return base;
    return color.a == 1 ? color : Color.alphaBlend(color, base);
  }

  static Color foreground(Color fill) =>
      fill.computeLuminance() > .179 ? Colors.black : Colors.white;

  /// Preset, custom and platform accents are also used as normal-size text.
  static Color _readable(
    Color candidate,
    Color surface,
    Color layer,
    bool dark, {
    Color? selected,
  }) {
    final target = dark ? Colors.white : Colors.black;
    final base = surface.computeLuminance() + .05;
    final tint = selected?.computeLuminance();
    bool passes(Color color) {
      final luminance = color.computeLuminance() + .05;
      if (dark ? luminance < 4.55 * base : base < 4.55 * luminance)
        return false;
      final background =
          (tint ?? _container(color, layer, dark).computeLuminance()) + .05;
      return dark
          ? luminance >= 4.55 * background
          : background >= 4.55 * luminance;
    }

    final opaque = candidate.withAlpha(255);
    if (passes(opaque)) return opaque;
    var low = 0.0;
    var high = 1.0;
    for (var i = 0; i < 9; i++) {
      final mid = (low + high) / 2;
      if (passes(Color.lerp(opaque, target, mid)!)) {
        high = mid;
      } else {
        low = mid;
      }
    }
    return Color.lerp(opaque, target, high)!;
  }

  static Color _container(Color color, Color layer, bool dark) =>
      Color.alphaBlend(color.withValues(alpha: dark ? .14 : .10), layer);

  factory AppColors.create({
    required Brightness brightness,
    bool pureBlack = false,
    Color? accent,
    ColorScheme? dynamicScheme,
  }) {
    final dark = brightness == Brightness.dark;
    final oled = dark && pureBlack;
    final palette = !dark
        ? NovaPalette.light
        : oled
        ? NovaPalette.amoled
        : NovaPalette.dark;
    final layer = palette.surface;
    final text = palette.text;
    final primary = _readable(
      dynamicScheme?.primary ?? accent ?? palette.accent,
      palette.highest,
      layer,
      dark,
    );
    final selected = _container(primary, layer, dark);
    final muted = _readable(
      palette.secondary,
      palette.highest,
      layer,
      dark,
      selected: selected,
    );
    final error = dark ? const Color(0xffffaca9) : const Color(0xffa42d39);
    final scheme =
        (dynamicScheme ??
                ColorScheme.fromSeed(
                  seedColor: primary,
                  brightness: brightness,
                ))
            .copyWith(
              brightness: brightness,
              primary: primary,
              onPrimary: foreground(primary),
              secondary: muted,
              onSecondary: foreground(muted),
              primaryContainer: selected,
              onPrimaryContainer: text,
              surface: palette.background,
              surfaceDim: dark ? palette.background : palette.highest,
              surfaceBright: dark ? palette.highest : layer,
              surfaceContainerLowest: dark ? palette.background : layer,
              surfaceContainerLow: palette.inset,
              surfaceContainer: layer,
              surfaceContainerHigh: palette.elevated,
              surfaceContainerHighest: palette.highest,
              onSurface: text,
              onSurfaceVariant: muted,
              surfaceTint: Colors.transparent,
              outline: palette.outline,
              outlineVariant: palette.divider,
              error: error,
              onError: foreground(error),
              errorContainer: _container(error, layer, dark),
              onErrorContainer: text,
              scrim: dark ? const Color(0x99000000) : const Color(0x66000000),
            );
    return AppColors._(
      scheme: scheme,
      success: dark ? const Color(0xff8ed6b2) : const Color(0xff236945),
      warning: dark ? const Color(0xffe7c388) : const Color(0xff80500e),
      sky: dark ? const Color(0xff9ac6eb) : const Color(0xff305f91),
      iris: dark ? const Color(0xffbfb1e9) : const Color(0xff60508d),
      peach: dark ? const Color(0xffecb59c) : const Color(0xff954726),
    );
  }

  @override
  AppColors copyWith({
    ColorScheme? scheme,
    Color? success,
    Color? warning,
    Color? sky,
    Color? iris,
    Color? peach,
  }) => AppColors._(
    scheme: scheme ?? this.scheme,
    success: success ?? this.success,
    warning: warning ?? this.warning,
    sky: sky ?? this.sky,
    iris: iris ?? this.iris,
    peach: peach ?? this.peach,
  );

  @override
  AppColors lerp(AppColors? other, double t) {
    if (other == null || identical(this, other)) return this;
    return AppColors._(
      scheme: ColorScheme.lerp(scheme, other.scheme, t),
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      sky: Color.lerp(sky, other.sky, t)!,
      iris: Color.lerp(iris, other.iris, t)!,
      peach: Color.lerp(peach, other.peach, t)!,
    );
  }
}

extension AppThemeContext on BuildContext {
  AppColors get appColors {
    final theme = Theme.of(this);
    return theme.extension<AppColors>() ??
        (theme.brightness == Brightness.dark
            ? AppColors.dark
            : AppColors.light);
  }
}
