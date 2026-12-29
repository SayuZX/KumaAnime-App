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
    _active = true;
  }

  Future<String?> import(String sourcePath, {String? label}) async {
    final ext = sourcePath.contains('.')
        ? sourcePath.split('.').last.toLowerCase()
        : '';
    if (!allowedExtensions.contains(ext)) return 'unsupported-format';

    try {
      final source = File(sourcePath);
      if (!await source.exists()) return 'file-missing';
      final size = await source.length();
      if (size > _maxBytes) return 'too-large';

      final dir = await _fontDir();
      final target = File('${dir.path}/emoji.$ext');
      if (ext == 'bin') {
        final bytes = await source.readAsBytes();
        await _registerBytes(await KumaFontVault.decodeOriginal(bytes));
        await source.copy(target.path);
      } else {
        await source.copy(target.path);
        await _register(target);
      }

      final box = await _box();
      await box.put(_pathKey, target.path);
      final name = label ?? sourcePath.split(RegExp(r'[\\/]')).last;
      await box.put(_nameKey, name);
      displayName.value = name;
      Logs.app.log("emoji font imported: $name");
      return null;
    } catch (err) {
      Logs.app.log("emoji font import failed: $err");
      return err.toString();
    }
  }

  Future<void> clear() async {
    try {
      final box = await _box();
      final path = (box.get(_pathKey) ?? '').toString();
      if (path.isNotEmpty) {
        final file = File(DesktopStorageMigration.resolveStoredPath(path));
        if (await file.exists()) await file.delete();
      }
      await box.delete(_pathKey);
      await box.delete(_nameKey);
    } catch (err) {
      Logs.app.log("emoji font clear failed: $err");
    }
    _active = false;
    displayName.value = '';
  }
}
