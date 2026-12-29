
import 'package:flutter/foundation.dart';

import '../controllers/settings.dart';
import 'appearance_config.dart';
import 'appearance_store.dart';
import 'gallery.dart';

class AppearanceDraft extends ChangeNotifier {
  AppearanceDraft(this.room) : owner = NChatSettings.instance.owner {
    _defaults = room == null ? const {} : AppearanceStore.read(null);
    _base = AppearanceStore.read(room);
    _library = AppearanceLibrary.read(
      NChatSettings.instance.text('appearanceLibrary'),
    );
  }

  final String? room;
  final String? owner;
  late Map<String, Object> _defaults;
  late Map<String, Object> _base;
  late AppearanceLibrary _library;
  final _patch = <String, Object?>{};
  final _images = <String, Uint8List>{};
  Map<String, Object>? _snapshot;
  bool _libraryChanged = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _images.clear();
    super.dispose();
  }

  bool get dirty => _patch.isNotEmpty || _libraryChanged || _images.isNotEmpty;
  bool get ownerMatches => owner == NChatSettings.instance.owner;
  AppearanceLibrary get library => _library;
  Map<String, Object> get values => _snapshot ??= {
    ..._base,
    for (final e in _patch.entries)
      e.key: e.value ?? _defaults[e.key] ?? AppearanceConfig.initial(e.key),
  };
  T get<T>(String key) => (values[key] ?? AppearanceConfig.initial(key)) as T;
  bool get separate => get('separate');
  String galleryKey(bool dark) => dark ? 'galleryDarkPath' : 'galleryPath';
  Uint8List? image(bool dark) => _images[galleryKey(dark)];

  void _changed() {
    _snapshot = null;
    if (!_disposed) notifyListeners();
  }

  void edit(Map<String, Object?> changes) {
    for (final e in changes.entries) {
      _patch[e.key] = e.value;
      if (AppearanceConfig.localKeys.contains(e.key)) _images.remove(e.key);
    }
    _changed();
  }

  void change(String key, Object? value) => edit({
    if (AppearanceConfig.bubbleKeys.contains(key) && key != 'style')
      'style': 'custom',
    if (key == 'accent') 'dynamicAccent': value == null ? null : false,
    if (key == 'style' && value == null)
      for (final field in AppearanceConfig.bubbleKeys) field: null,
    key: value,
  });

  void preset(String name) {
    if (name == 'custom') return change('style', name);
    edit({
      for (final key in AppearanceConfig.bubbleKeys)
        key: AppearanceConfig.initial(key),
      ...AppearanceConfig.presets[name]!,
      'style': name,
    });
  }

  void reset(Iterable<String> keys) =>
      edit({for (final key in keys) key: null});

  void useGallery(bool dark, Uint8List bytes) {
    _images[galleryKey(dark)] = bytes;
    _patch[AppearanceConfig.wallKey(dark, 'wallpaper')] = 'gallery';
    _changed();
  }

  void useTheme(String code) {
    final data = AppearanceConfig.decode(code);
    if (data['wallpaper'] == 'gallery' ||
        data['dark.wallpaper'] == 'gallery' ||
        (data['wallpaper'] == 'anime' &&
            data['art']?.toString().isNotEmpty != true) ||
        (data['dark.wallpaper'] == 'anime' &&
            data['dark.art']?.toString().isNotEmpty != true)) {
      throw const FormatException();
    }
    _images.clear();
    edit({
      for (final key in AppearanceConfig.keys)
        key: AppearanceConfig.initial(key),
      ...data,
    });
  }

  void updateLibrary({List<int>? palette, Map<String, String>? themes}) {
    final next = AppearanceLibrary(
      palette: palette ?? library.palette,
      themes: themes ?? library.themes,
    );
    next.encode();
    _library = next;
    _libraryChanged = true;
    notifyListeners();
  }

  Future<Map<String, Object?>> _prepare({required bool wallpapersOnly}) async {
    final patch = <String, Object?>{
      if (wallpapersOnly)
        for (final key in AppearanceConfig.wallKeys)
          key: values[key] ?? AppearanceConfig.initial(key)
      else
        ..._patch,
    };
    for (final dark in [false, true]) {
      final paper = AppearanceConfig.wallKey(dark, 'wallpaper');
      final path = galleryKey(dark);
      if (patch.containsKey(paper) && patch[paper] != 'gallery') {
        patch[path] = null;
        continue;
      }
      final bytes = image(dark);
      if (bytes != null && get<String>(paper) == 'gallery') {
        patch[path] = await GalleryWallpaper.save(bytes, owner);
      }
    }
    return patch;
  }

  Future<bool> save() async {
    final patch = await _prepare(wallpapersOnly: false);
    if (!ownerMatches || _disposed) return false;
    if (_libraryChanged && room != null) {
      if (!await AppearanceStore.apply(null, {
        'appearanceLibrary': library.encode(),
      }))
        return false;
      _libraryChanged = false;
    } else if (_libraryChanged) {
      patch['appearanceLibrary'] = library.encode();
    }
    if (!ownerMatches) return false;
    final saved = await AppearanceStore.apply(room, patch);
    if (!saved || !ownerMatches) return false;
    _libraryChanged = false;
    _patch.clear();
    _images.clear();
    _defaults = room == null ? const {} : AppearanceStore.read(null);
    _base = AppearanceStore.read(room);
    _changed();
    return true;
  }

  Future<bool> applyWallpaper(Iterable<String> ids, {required bool all}) async {
    final patch = await _prepare(wallpapersOnly: true);
    if (!ownerMatches) return false;
    if (all && !await AppearanceStore.apply(null, patch)) return false;
    final Map<String, Object?> changes = all
        ? {for (final key in AppearanceConfig.wallKeys) key: null}
        : patch;
    for (final id in ids) {
      if (!ownerMatches || !await AppearanceStore.apply(id, changes))
        return false;
    }
    if (!ownerMatches) return false;
    // Applying to selected chats consumes the wallpaper draft even when the
    // current scope was not selected. A later Save must not publish it globally.
    _patch.removeWhere((key, _) => AppearanceConfig.wallKeys.contains(key));
    _images.clear();
    _defaults = room == null ? const {} : AppearanceStore.read(null);
    _base = AppearanceStore.read(room);
    _changed();
    return true;
  }
}
