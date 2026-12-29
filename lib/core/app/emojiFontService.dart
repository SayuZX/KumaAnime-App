import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/desktopStorageMigration.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/kumaFontVault.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:path_provider/path_provider.dart';

class EmojiFontService {
  EmojiFontService._();

  static final EmojiFontService instance = EmojiFontService._();

  static const String familyName = 'KumaEmoji';
  static const String _pathKey = 'emoji_font_path';
  static const String _nameKey = 'emoji_font_name';
  static const int _maxBytes = 32 * 1024 * 1024;

  static const Set<String> allowedExtensions = {'ttf', 'otf', 'ttc', 'bin'};

  final ValueNotifier<String> displayName = ValueNotifier<String>('');

  bool _loaded = false;
  bool _active = false;

  bool get active => _active;

  List<String>? get fallback => _active ? const [familyName] : null;

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<Directory> _fontDir() async {
    final dir = await getApplicationSupportDirectory();
    final target = Directory('${dir.path}/emoji');
    if (!await target.exists()) await target.create(recursive: true);
    return target;
  }

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final box = await _box();
      final path = (box.get(_pathKey) ?? '').toString();
      if (path.isEmpty) return;
      final file = File(DesktopStorageMigration.resolveStoredPath(path));
      if (!await file.exists()) {
        await box.delete(_pathKey);
        await box.delete(_nameKey);
        return;
      }
      await _register(file);
      _active = true;
      displayName.value = (box.get(_nameKey) ?? '').toString();
    } catch (err) {
      Logs.app.log("emoji font load failed: $err");
    }
  }

  Future<void> _register(File file) async {
    final bytes = await file.readAsBytes();
    await _registerBytes(
      file.path.endsWith('.bin')
          ? await KumaFontVault.decodeOriginal(bytes)
          : bytes,
    );
  }

  Future<void> _registerBytes(Uint8List bytes) async {
    final loader = FontLoader(familyName)
      ..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
  }

  Future<void> import(String sourcePath, {String? label}) async {
    final source = File(sourcePath);
    final ext = sourcePath.split('.').last.toLowerCase();
    if (!allowedExtensions.contains(ext)) throw const FormatException();
    final size = await source.length();
    if (size == 0 || size > _maxBytes) throw const FormatException();
    final dir = await _fontDir();
    final box = await _box();
    final previous = box.get(_pathKey) as String?;
    final name = label ?? source.uri.pathSegments.last;
    final staged = await dir.createTemp('import-');
    final target = File('${staged.path}/emoji.$ext');
    var saved = false;
    try {
      await source.copy(target.path);
      await _register(target);
      await box.putAll({_pathKey: target.path, _nameKey: name});
      saved = true;
      _active = true;
      displayName.value = name;
    } finally {
      if (!saved) await _remove(target.path);
    }
    await _remove(previous);
  }

  Future<void> clear() async {
    final box = await _box();
    final path = box.get(_pathKey) as String?;
    await box.deleteAll([_pathKey, _nameKey]);
    _active = false;
    displayName.value = '';
    await _remove(path);
  }

  Future<void> _remove(String? path) async {
    if (path == null || path.isEmpty) return;
    final file = File(DesktopStorageMigration.resolveStoredPath(path));
    try {
      if (await file.exists()) await file.delete();
      if (file.parent.uri.pathSegments.where((part) => part.isNotEmpty).last.startsWith('import-')) {
        await file.parent.delete();
      }
    } on FileSystemException catch (error) {
      Logs.app.log('Emoji font cleanup failed: ${error.runtimeType}');
    }
  }
}
