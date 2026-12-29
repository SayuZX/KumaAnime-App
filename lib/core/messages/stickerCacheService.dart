import 'dart:io';

import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:kumaanime/core/app/desktopStorageMigration.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';

class StickerDownloadResult {
  const StickerDownloadResult({required this.done, required this.failed});

  final List<TelegramSticker> done;
  final List<TelegramSticker> failed;

  bool get hasFailures => failed.isNotEmpty;
}

class StickerCacheService {
  StickerCacheService._();

  static final StickerCacheService instance = StickerCacheService._();

  static const String _manifestKey = 'sticker_local_cache';
  static const int _concurrency = 3;

  Map<String, String>? _manifest;
  Directory? _dir;

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<Map<String, String>> _loadManifest() async {
    final cached = _manifest;
    if (cached != null) return cached;
    final box = await _box();
    final raw = (box.get(_manifestKey) as Map?) ?? const {};
    final manifest = raw.map(
      (key, value) => MapEntry(key.toString(), value.toString()),
    );
    _manifest = manifest;
    return manifest;
  }

  Future<void> _saveManifest(Map<String, String> manifest) async {
    _manifest = manifest;
    final box = await _box();
    await box.put(_manifestKey, manifest);
  }

  Future<Directory> _stickersDir() async {
    final cached = _dir;
    if (cached != null) return cached;
    final support = await getApplicationSupportDirectory();
    final dir = Directory('${support.path}/stickers');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  String _extensionOf(String url) {
    final clean = url.toLowerCase().split('?').first;
    if (clean.endsWith('.webm')) return 'webm';
    if (clean.endsWith('.tgs')) return 'tgs';
    if (clean.endsWith('.png')) return 'png';
    if (clean.endsWith('.jpg') || clean.endsWith('.jpeg')) return 'jpg';
    return 'webp';
  }

  Future<String?> localPathFor(String fileId) async {
    if (fileId.isEmpty) return null;
    final sticker = ResourceScope.file('stickers', '$fileId.webp');
    if (sticker != null) return sticker.path;
    final manifest = await _loadManifest();
    final path = manifest[fileId];
    if (path == null) return null;
    final resolvedPath = DesktopStorageMigration.resolveStoredPath(path);
    if (await File(resolvedPath).exists()) return resolvedPath;
    final next = Map<String, String>.from(manifest)..remove(fileId);
    await _saveManifest(next);
    return null;
  }

  Future<bool> isCached(String fileId) async =>
      await localPathFor(fileId) != null;

  Future<String?> ensureCached(String fileId) async {
    final existing = await localPathFor(fileId);
    if (existing != null) return existing;
    try {
      final url = await TelegramStickerService.instance
          .resolve('${TelegramStickerService.urlPrefix}$fileId');
      if (url == null) return null;
      final response = await http.get(Uri.parse(url));
      if (response.statusCode < 200 || response.statusCode > 299) return null;
      final dir = await _stickersDir();
      final ext = _extensionOf(url);
      final file = File('${dir.path}/$fileId.$ext');
      await file.writeAsBytes(response.bodyBytes, flush: true);
      final manifest = await _loadManifest();
      final next = Map<String, String>.from(manifest)..[fileId] = file.path;
      await _saveManifest(next);
      return file.path;
    } catch (err) {
      Logs.messages.log('sticker cache download failed for $fileId: $err');
      return null;
    }
  }

  Future<StickerDownloadResult> downloadPack(
    TelegramStickerPack pack, {
    void Function(int done, int total)? onProgress,
  }) async {
    final targets = pack.stickers.where((s) => s.renderable).toList();
    var completed = 0;
    final done = <TelegramSticker>[];
    final failed = <TelegramSticker>[];

    Future<void> runOne(TelegramSticker sticker) async {
      final path = await ensureCached(sticker.fileId);
      if (path != null) {
        done.add(sticker);
      } else {
        failed.add(sticker);
      }
      completed++;
      onProgress?.call(completed, targets.length);
    }

    for (var i = 0; i < targets.length; i += _concurrency) {
      final batch = targets.skip(i).take(_concurrency).map(runOne);
      await Future.wait(batch);
    }

    return StickerDownloadResult(done: done, failed: failed);
  }

  Future<void> deletePackFiles(TelegramStickerPack pack) async {
    final manifest = await _loadManifest();
    final next = Map<String, String>.from(manifest);
    for (final sticker in pack.stickers) {
      final path = next.remove(sticker.fileId);
      if (path == null) continue;
      try {
        final file = File(DesktopStorageMigration.resolveStoredPath(path));
        if (await file.exists()) await file.delete();
      } catch (err) {
        Logs.messages.log('sticker cache delete failed: $err');
      }
    }
    await _saveManifest(next);
  }
}
