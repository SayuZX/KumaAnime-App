import 'dart:convert';

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

/// Only scalar, versioned appearance settings can cross the theme boundary.
/// Gallery file names and message shortcuts never enter an exported theme.
abstract final class AppearanceConfig {
  static const version = 1;
  static const maxBytes = 4096;
  static const maxLibraryBytes = 32768;
  static const maxPalette = 16;
  static const maxName = 40;
  static const scalarKeys = {
    'fontSize',
    'bubbleRadius',
    'density',
    'incomingColor',
    'outgoingColor',
    'wallpaper',
  };
  static const localKeys = {'galleryPath', 'galleryDarkPath'};
  static const seasonalKeys = {'disableSeasonal', 'seasonalMode'};
  static const bubbleColors = {
    'incomingColor',
    'outgoingColor',
    'incomingEnd',
    'outgoingEnd',
    'text',
    'timestamp',
    'receipt',
    'reply',
    'reaction',
    'border',
  };
  static const colors = {'accent', 'background', ...bubbleColors};
  static const wallpapers = [
    ...NChatWallpaper.ids,
    'solid',
    'gradient',
    'abstract',
    'anime',
    'nature',
    'minimal',
    'dynamic',
    'seasonal',
    'gallery',
  ];
  static const presets = <String, Map<String, Object>>{
    'nova': {},
    'classic': {'bubbleRadius': 7, 'borderWidth': 1, 'shadow': 10},
    'rounded': {'bubbleRadius': 24, 'padding': 15, 'tail': false},
    'compact': {'bubbleRadius': 10, 'padding': 8, 'spacing': 3},
    'minimal': {
      'tail': false,
      'bubbleRadius': 5,
      'opacity': 90,
      'compactLinks': true,
    },
    'gradient': {'bubbleRadius': 19, 'gradient': true, 'shadow': 8},
    'glass': {
      'opacity': 78,
      'borderWidth': 1,
      'shadow': 14,
      'bubbleRadius': 18,
    },
    'custom': {},
  };
  static const bubbleKeys = {
    ...bubbleColors,
    'bubbleRadius',
    'padding',
    'spacing',
    'opacity',
    'shadow',
    'borderWidth',
    'tail',
    'group',
    'compactLinks',
    'gradient',
    'style',
  };
  static const options = {
    'mode': ['app', 'system', 'light', 'dark', 'amoled', 'custom'],
    'font': ['', ...AppTypography.families, 'PlayfairDisplay'],
    'navigation': ['standard', 'compact', 'labeled'],
    'icons': ['outlined', 'filled', 'active'],
  };
  static const ranges = <String, (int, int, int)>{
    'fontSize': (12, 24, 0),
    'bubbleRadius': (1, 32, 0),
    'avatar': (24, 48, 32),
    'density': (-1, 1, 0),
    'messageDensity': (-1, 1, 0),
    'intensity': (0, 100, 100),
    'padding': (6, 20, 12),
    'spacing': (1, 16, 6),
    'opacity': (65, 100, 100),
    'borderWidth': (0, 4, 0),
    'shadow': (0, 40, 0),
  };
  static const wallRanges = <String, (int, int, int)>{
    'blur': (0, 16, 0),
    'brightness': (25, 175, 100),
    'dim': (0, 90, 0),
    'saturation': (0, 200, 100),
    'pattern': (0, 100, 6),
    'direction': (0, 360, 45),
    'x': (-100, 100, 0),
    'y': (-100, 100, 0),
    'zoom': (100, 300, 100),
  };
  static const flags = {
    'dynamicAccent': true,
    'tail': true,
    'group': true,
    'gradient': false,
    'compactLinks': false,
    'separate': false,
  };
  static String wallKey(bool dark, String key) => dark ? 'dark.$key' : key;
  static final wallKeys = <String>{
    'separate',
    ...localKeys,
    for (final dark in [true, false])
      for (final key in [
        'wallpaper',
        'start',
        'end',
        'art',
        'parallax',
        ...wallRanges.keys,
      ])
        wallKey(dark, key),
  };
  static final keys = <String>{
    ...colors,
    ...options.keys,
    ...ranges.keys,
    ...flags.keys,
    'style',
    ...wallKeys.difference(localKeys),
  };

  static Object initial(String key) {
    final name = key.startsWith('dark.') ? key.substring(5) : key;
    return ranges[name]?.$3 ??
        wallRanges[name]?.$3 ??
        flags[name] ??
        options[name]?.first ??
        switch (name) {
          'wallpaper' => 'dots',
          'seasonalMode' => 'auto',
          'disableSeasonal' => false,
          'style' => 'nova',
          'parallax' => false,
          'art' || 'galleryPath' || 'galleryDarkPath' || 'quickReaction' => '',
          _ => 0,
        };
  }

  static bool isColor(Object? value) =>
      value is int && value >= 0xff000000 && value <= 0xffffffff;

  static final _art = RegExp(
    r'^https://(?:s[1-4]\.anilist\.co/file/anilistcdn/media/anime/cover/(?:large|medium|extraLarge)/[a-zA-Z0-9_-]+|cdn\.myanimelist\.net/images/anime/\d+/\d+[lt]?)\.(?:png|jpe?g|webp)$',
  );
  static bool validArt(String url) => url.length <= 320 && _art.hasMatch(url);

  static bool valid(String key, Object? value) {
    if (!keys.contains(key)) return false;
    final name = key.startsWith('dark.') ? key.substring(5) : key;
    if (value is! double && value == initial(key)) return true;
    final range = ranges[name] ?? wallRanges[name];
    if (range != null)
      return value is int && value >= range.$1 && value <= range.$2;
    if (colors.contains(name) || name == 'start' || name == 'end')
      return isColor(value);
    if (flags.containsKey(name) || name == 'parallax') return value is bool;
    if (value is! String) return false;
    return switch (name) {
      'wallpaper' => wallpapers.contains(value),
      'style' => presets.containsKey(value),
      'art' => validArt(value),
      _ => options[name]?.contains(value) ?? false,
    };
  }

  static String _encode(Object data, int limit) {
    final result = jsonEncode(data);
    if (utf8.encode(result).length > limit) throw const FormatException();
    return result;
  }

  static Map<String, dynamic> _read(String text, int limit) {
    if (text.length > limit || utf8.encode(text).length > limit)
      throw const FormatException();
    final decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic> ||
        decoded['v'] is! int ||
        decoded['v'] != version) {
      throw const FormatException();
    }
    return decoded;
  }

  static String encode(Map<String, Object> values) => _encode({
    'v': version,
    'values': {
      for (final e in values.entries)
        if (valid(e.key, e.value)) e.key: e.value,
    },
  }, maxBytes);

  static Map<String, Object> decode(String text) {
    final data = _read(text, maxBytes);
    final values = data['values'];
    if (data.length != 2 ||
        values is! Map<String, dynamic> ||
        values.isEmpty ||
        values.entries.any((e) => !valid(e.key, e.value)))
      throw const FormatException();
    return values.cast<String, Object>();
  }

  static Map<String, Object> stored(String text) {
    if (text.isEmpty) return const {};
    try {
      return decode(text);
    } on FormatException {
      return const {};
    }
  }

  static String exportTheme(Map<String, Object> values) => encode({
    for (final e in values.entries)
      if (e.key != 'quickReaction' &&
          e.key != 'style' &&
          e.value != initial(e.key) &&
          (e.key != 'art' || values['wallpaper'] == 'anime') &&
          (e.key != 'dark.art' || values['dark.wallpaper'] == 'anime'))
        e.key: e.value == 'gallery' ? 'dots' : e.value,
    'style': values['style'] ?? 'nova',
  });
}

class AppearanceLibrary {
  const AppearanceLibrary({this.palette = const [], this.themes = const {}});
  final List<int> palette;
  final Map<String, String> themes;

  static bool validName(String name) =>
      name.trim().isNotEmpty &&
      name.length <= AppearanceConfig.maxName &&
      !name.contains(RegExp(r'[\x00-\x1f]'));

  String encode() => AppearanceConfig._encode({
    'v': AppearanceConfig.version,
    'themes': themes,
    'palette': palette,
  }, AppearanceConfig.maxLibraryBytes);

  factory AppearanceLibrary.read(String text) {
    if (text.isEmpty) return const AppearanceLibrary();
    try {
      final data = AppearanceConfig._read(
        text,
        AppearanceConfig.maxLibraryBytes,
      );
      final themes = data['themes'];
      final palette = data['palette'];
      return AppearanceLibrary(
        palette: palette is List
            ? palette
                  .whereType<int>()
                  .where(AppearanceConfig.isColor)
                  .toSet()
                  .take(AppearanceConfig.maxPalette)
                  .toList()
            : const [],
        themes: {
          if (themes is Map<String, dynamic>)
            for (final e in themes.entries)
              if (validName(e.key) &&
                  e.value is String &&
                  e.value.length <= AppearanceConfig.maxBytes)
                e.key: e.value as String,
        },
      );
    } on FormatException {
      return const AppearanceLibrary();
    }
  }
}
