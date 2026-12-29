import '../controllers/settings.dart';
import 'appearance_config.dart';

/// A room stores only the changed fields, not a snapshot of its parent theme.
abstract final class AppearanceStore {
  static NChatSettings get _settings => NChatSettings.instance;

  static Map<String, Object> _overrides(String? room) {
    final value = _settings.text('appearance', room: room);
    return {
      if (value.isNotEmpty &&
          (room == null || _settings.overridden('appearance', room: room)))
        ...AppearanceConfig.stored(value),
    };
  }

  static Map<String, Object> read(String? room) {
    final values = _overrides(null);
    final overrides = room == null ? const <String, Object>{} : _overrides(room);
    if (overrides.isNotEmpty) values.addAll(overrides);
    if (room == null) {
      for (final key in AppearanceConfig.seasonalKeys) {
        values[key] = _settings.value(key);
      }
    }
    for (final key in AppearanceConfig.scalarKeys) {
      final value = _settings.value(key, room: room);
      if (value != null && AppearanceConfig.valid(key, value))
        values[key] = value;
    }
    for (final key in {...AppearanceConfig.localKeys, 'quickReaction'}) {
      if (room != null && AppearanceConfig.localKeys.contains(key) &&
          !_settings.overridden(key, room: room)) {
        final dark = key == 'galleryDarkPath';
        final ownPaper = dark
            ? overrides.containsKey('dark.wallpaper')
            : _settings.overridden('wallpaper', room: room);
        // A photo selected on another device is not the account's local photo.
        if (ownPaper) continue;
      }
      final value = _settings.text(key, room: room);
      if (value.isNotEmpty) values[key] = value;
    }
    return values;
  }

  static Future<bool> apply(String? room, Map<String, Object?> changes) {
    final patch = <String, dynamic>{};
    Map<String, Object>? extra;
    var extraChanged = false;
    for (final e in changes.entries) {
      final key = e.key;
      if (AppearanceConfig.scalarKeys.contains(key) ||
          (room == null && AppearanceConfig.seasonalKeys.contains(key)) ||
          AppearanceConfig.localKeys.contains(key) ||
          key == 'quickReaction' ||
          key == 'appearanceLibrary') {
        if (_settings.overridden(key, room: room)
            ? _settings.value(key, room: room) != e.value
            : e.value != null) {
          patch[key] = e.value;
        }
        continue;
      }
      extra ??= _overrides(room);
      if (e.value == null) {
        if (extra.remove(key) != null) extraChanged = true;
      } else if (extra[key] != e.value &&
          AppearanceConfig.valid(key, e.value)) {
        extra[key] = e.value!;
        extraChanged = true;
      }
    }
    if (extraChanged && extra != null)
      patch['appearance'] = extra.isEmpty
          ? null
          : AppearanceConfig.encode(extra);
    if (patch.isEmpty) return Future.value(true);
    return _settings.update(patch, room: room);
  }
}
