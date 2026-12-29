import 'dart:async';
import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/batteryMonitorService.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/theme/app_theme.dart';
import 'package:kumaanime/core/ui/theme/app_theme_mode.dart';
import 'package:kumaanime/core/ui/theme/theme_presets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';

class AppProvider with ChangeNotifier, WidgetsBindingObserver {
  AppProvider({ThemePreset preset = ThemePreset.nova}) : _preset = preset {
    WidgetsBinding.instance.addObserver(this);
    BatteryMonitorService.instance.start();
    BatteryMonitorService.instance.addListener(justRefresh);
    _resolveAppearance();
  }

  ThemePreset _preset;
  ThemePreset get preset => _preset;
  AppThemeMode get mode => AppThemeMode.fromSettings(currentUserSettings);
  Brightness get _platform =>
      WidgetsBinding.instance.platformDispatcher.platformBrightness;
  bool get isDark => appTheme.isDark;
  bool get dynamicColors => currentUserSettings?.materialTheme == true;
  String get fontFamily => currentUserSettings?.fontFamily ?? 'NotoSans';
  int _appearanceRevision = 0;
  int get appearanceRevision => _appearanceRevision;
  late ThemeData _materialTheme;
  ThemeData get materialTheme => _materialTheme;
  ColorScheme? _dynamicLight;
  ColorScheme? _dynamicDark;
  bool _requestedDynamic = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    BatteryMonitorService.instance.removeListener(justRefresh);
    super.dispose();
  }

  @override
  void didChangePlatformBrightness() {
    if (mode != AppThemeMode.system || _platform == appTheme.scheme.brightness)
      return;
    _applyAppearance();
  }

  @override
  void didChangeAccessibilityFeatures() => justRefresh();

  void _resolveAppearance() {
    if (currentUserSettings?.materialTheme == true && !_requestedDynamic) {
      _requestedDynamic = true;
      unawaited(_loadDynamicColors());
    }
    appTheme = _preset.resolve(
      currentUserSettings,
      _platform,
      dynamicLight: _dynamicLight,
      dynamicDark: _dynamicDark,
    );
    _materialTheme = AppTheme.build(appTheme);
  }

  Future<void> _loadDynamicColors() async {
    try {
      final palette = await DynamicColorPlugin.getCorePalette();
      if (palette != null) {
        _dynamicLight = palette.toColorScheme();
        _dynamicDark = palette.toColorScheme(brightness: Brightness.dark);
      } else {
        final seed = await DynamicColorPlugin.getAccentColor();
        if (seed == null) return;
        _dynamicLight = ColorScheme.fromSeed(seedColor: seed);
        _dynamicDark = ColorScheme.fromSeed(
          seedColor: seed,
          brightness: Brightness.dark,
        );
      }
    } on PlatformException {
      _requestedDynamic = false;
      return;
    }
    if (currentUserSettings?.materialTheme == true) _applyAppearance();
  }

  void _applyAppearance() {
    if (_disposed) return;
    _resolveAppearance();
    _appearanceRevision++;
    notifyListeners();
  }

  Future<void> applyThemeMode(
    AppThemeMode next, {
    bool blackInSystem = false,
  }) async {
    if (!await saveSettings(
      next.preference(_platform, blackInSystem: blackInSystem),
    )) return;
    _applyAppearance();
  }

  Future<void> setDynamicColors(bool enabled) async {
    if (!await saveSettings(SettingsModal(materialTheme: enabled))) return;
    _applyAppearance();
  }

  static const _accentKeys = ['accentColorValue', 'accentTheme'];

  Future<void> applyTheme(ThemePreset preset) async {
    if (!await saveSettings(
      SettingsModal(materialTheme: false),
      reset: _accentKeys,
      themeId: preset.id,
    )) return;
    _preset = preset;
    _applyAppearance();
  }

  Future<void> applyAccentTheme(String id) async {
    if (!await saveSettings(
      SettingsModal(accentTheme: id, materialTheme: false),
      reset: _accentKeys,
    )) return;
    _applyAppearance();
  }

  Future<void> applyAccentColor(int argb) async {
    if (!await saveSettings(
      SettingsModal(accentColorValue: argb, materialTheme: false),
      reset: _accentKeys,
    )) return;
    _applyAppearance();
  }

  Future<bool> resetAppearance() async {
    if (!await saveSettings(
      AppThemeMode.dark.preference(_platform),
      themeId: ThemePreset.nova.id,
      reset: const [
        ..._accentKeys,
        'materialTheme',
        'fontFamily',
        'textScale',
        'reduceMotion',
        'animationIntensity',
        'autoReduceOnLowBattery',
        'listLayout',
        'cardScale',
        'heroBlur',
        'filmGridScale',
        'filmGridColumns',
        'navbarTranslucency',
        'useOldNavbar',
        'nativeTitle',
      ],
    )) return false;
    _preset = ThemePreset.nova;
    _applyAppearance();
    return true;
  }

  Future<void> updateAppearance(SettingsModal change) async {
    if (!await saveSettings(change)) return;
    if (_disposed) return;
    if (change.fontFamily != null ||
        change.reduceMotion != null ||
        change.animationIntensity != null ||
        change.autoReduceOnLowBattery != null) {
      _materialTheme = AppTheme.build(appTheme);
    }
    _appearanceRevision++;
    notifyListeners();
  }

  void justRefresh() {
    if (_disposed) return;
    _materialTheme = AppTheme.build(appTheme);
    _appearanceRevision++;
    notifyListeners();
  }

  bool _isFullScreen = false;

  bool get isFullScreen => _isFullScreen;

  String _windowTitle = appName;

  String get windowTitle => _windowTitle;

  Color? _titleBarColor;

  Color? get titleBarColor => _titleBarColor;

  // For desktops
  bool _showTitleBar = false;

  bool get showTitleBar => _showTitleBar;

  set showTitleBar(bool pip) {
    _showTitleBar = pip;
    notifyListeners();
  }

  set windowTitle(String newTitle) {
    _windowTitle = newTitle;
    notifyListeners();
  }

  set isFullScreen(bool fs) {
    _isFullScreen = fs;
    notifyListeners();
  }

  /// Set the title bar color (only works on windows)
  /// If null, default system color is used
  void setTitlebarColor(Color? color) {
    _titleBarColor = color;
    notifyListeners();
  }

  /// Set the window mode to fullscreen or windowed
  Future<void> setFullScreen(bool fs) async {
    if (Platform.isAndroid) return;
    await windowManager.setFullScreen(fs);
    isFullScreen = fs;
  }
}
