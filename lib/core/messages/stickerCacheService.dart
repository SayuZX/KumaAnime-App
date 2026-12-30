import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/desktopStorageMigration.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:path_provider/path_provider.dart';

class StickerCacheService {
  StickerCacheService._();

  static final instance = StickerCacheService._();
  static const _manifestKey = 'sticker_local_cache';
  static const _maxFiles = 256;
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,512}$');
  final _pending = <String, Future<String?>>{};

  Future<String?> localPathFor(String fileId) async {
    if (!_id.hasMatch(fileId)) return null;
    final sticker = ResourceScope.file('stickers', '$fileId.webp');
    if (sticker != null) return sticker.path;
    final manifest = (await appBox()).get(_manifestKey) as Map?;
    final path = manifest?[fileId];
    if (path is! String) return null;
    final resolved = DesktopStorageMigration.resolveStoredPath(path);
    return await File(resolved).exists() ? resolved : null;
  }

  Future<String?> ensureCached(String fileId, TelegramStickerService service) {
    if (!_id.hasMatch(fileId)) return Future.value();
    return _pending.putIfAbsent(
      fileId,
      () => _download(fileId, service).whenComplete(() {
        _pending.remove(fileId);
      }),
    );
  }

  Future<String?> _download(String id, TelegramStickerService service) async {
    try {
      final existing = await localPathFor(id);
      if (existing != null) return existing;
      final url = await service.resolve(id);
      if (url == null) return null;
      final uri = Uri.parse(url);
      final response = await http.get(uri).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200 ||
          response.bodyBytes.isEmpty ||
          response.bodyBytes.length > 1024 * 1024)
        return null;
      final support = await getApplicationSupportDirectory();
      final dir = await Directory('${support.path}/stickers')
          .create(recursive: true);
      final digest = sha256.convert(utf8.encode(id));
      final file = File('${dir.path}/$digest.${uri.path.split('.').last}');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      final box = await appBox();
      // Hive exposes pending writes synchronously. Merge only after the last await.
      final manifest = Map<String, String>.from(
        box.get(_manifestKey) as Map? ?? const {},
      );
      manifest[id] = file.path;
      final evicted = <String>[];
      while (manifest.length > _maxFiles) {
        final path = manifest.remove(manifest.keys.first)!;
        if (File(path).parent.path == dir.path && !manifest.containsValue(path))
          evicted.add(path);
      }
      await box.put(_manifestKey, manifest);
      // Shared sticker IDs can outlive any one imported pack or recent list.
      for (final path in evicted) {
        try {
          await File(path).delete();
        } on FileSystemException catch (error) {
          Logs.messages.log('Sticker eviction failed: ${error.runtimeType}');
        }
      }
      return file.path;
    } catch (error) {
      Logs.messages.log('Sticker cache unavailable: ${error.runtimeType}');
      return null;
    }
  }
}
