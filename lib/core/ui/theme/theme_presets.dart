import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/theme/accent_themes.dart';
import 'package:kumaanime/core/ui/theme/app_colors.dart';
import 'package:kumaanime/core/ui/theme/app_theme_mode.dart';

/// IDs are persisted independently of the order in the picker.
enum ThemePreset {
  nova(12, 'Nova', AppColors.novaLight, AppColors.novaDark),
  lime(1, 'Lime Zest', Color(0xff506728), Color(0xffbad98f)),
  monochrome(2, 'Monochrome', Color(0xff30383e), Color(0xffdce2e6)),
  coldPurple(3, 'Cold Purple', Color(0xff604d89), Color(0xffc1b2e2)),
  hotPink(4, 'Hot Pink', Color(0xff954168), Color(0xffeda6c7)),
  amethyst(5, 'Amethyst', Color(0xff733e7b), Color(0xffdbb0e3)),
  mocha(6, 'Mocha', Color(0xff705047), Color(0xffd5b9ac)),
  sakura(7, 'Sakura', Color(0xff963c58), Color(0xffeeb0c1)),
  green(8, 'Jade', Color(0xff21634e), Color(0xff91cdb4)),
  star(9, 'Star', Color(0xff775513), Color(0xffe8ca86)),
  red(10, 'Coral', Color(0xff993f3d), Color(0xffeba8a2)),
  cozyKoala(11, 'Cozy Koala', Color(0xff256477), Color(0xff9dd2df));

  const ThemePreset(this.id, this.label, this.light, this.dark);
  final int id;
  final String label;
  final Color light;
  final Color dark;

  static ThemePreset fromId(int id) =>
      values.firstWhere((preset) => preset.id == id, orElse: () => nova);

  AppColors resolve(
    SettingsModal? settings,
    Brightness platform, {
    ColorScheme? dynamicLight,
    ColorScheme? dynamicDark,
  }) {
    final mode = AppThemeMode.fromSettings(settings);
    final brightness = mode.resolve(platform);
    final isDark = brightness == Brightness.dark;
    final black =
        mode == AppThemeMode.amoled ||
        (mode == AppThemeMode.system && settings?.amoledBackground == true);
    final dynamicScheme = settings?.materialTheme == true
        ? (isDark ? dynamicDark : dynamicLight)
        : null;
    final override = settings?.accentColorValue;
    final named = nchatAccentThemes[settings?.accentTheme];
    if (this == nova &&
        named == null &&
        override == null &&
        dynamicScheme == null) {
      if (!isDark) return AppColors.light;
      return black ? AppColors.amoled : AppColors.dark;
    }
    final accent = named != null
        ? (isDark ? named.dark : named.light)
        : override != null
        ? Color(override)
        : (isDark ? dark : light);
    return AppColors.create(
      brightness: brightness,
      pureBlack: black,
      accent: accent,
      dynamicScheme: dynamicScheme,
    );
  }
}
