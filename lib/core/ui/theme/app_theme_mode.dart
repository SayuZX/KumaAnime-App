import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/data/types.dart';

/// Only System follows the device. Dark always means the charcoal palette.
enum AppThemeMode {
  system,
  light,
  dark,
  amoled;

  static AppThemeMode fromSettings(SettingsModal? settings) {
    final black = settings?.amoledBackground == true;
    return switch (settings?.themeMode) {
      'system' => system,
      'light' => light,
      'amoled' => amoled,
      'dark' => black ? amoled : dark,
      _ => settings?.darkMode == false ? light : (black ? amoled : dark),
    };
  }

  Brightness resolve(Brightness platform) => switch (this) {
    system => platform,
    light => Brightness.light,
    dark || amoled => Brightness.dark,
  };

  SettingsModal preference(Brightness platform, {bool blackInSystem = false}) =>
      SettingsModal(
        themeMode: name,
        darkMode: resolve(platform) == Brightness.dark,
        amoledBackground: this == amoled || (this == system && blackInSystem),
      );
}
