import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:hive/hive.dart' show HiveError;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart' show IOClient;
import 'package:kumaanime/core/app/desktopStorageMigration.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart' show connectPublicMedia, mediaUri;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

part 'remoteStickerFormat.dart';
part 'remoteStickerTransfer.dart';

/// File names are a self-indexing manifest: a schema directory, the digest of
/// the versioned identity, the content checksum and a decoder-safe extension.
/// Neither URLs with access tokens nor user-supplied names reach the filesystem.
class StickerCacheService {
  StickerCacheService({
    Future<Directory> Function() storage = getApplicationSupportDirectory,
    http.Client Function()? client,
    this.maxFiles = 256,
    this.memoryEntries = 40,
    this.memoryBytes = 4 * _megabyte,
    this.diskBytes = 64 * _megabyte,
    this.requestTimeout = const Duration(seconds: 12),
    Future<void> Function(Duration)? delay,
    StickerCatalogService? catalog,
  }) : assert(maxFiles > 0 && memoryEntries >= 0 && memoryBytes >= 0 && diskBytes > 0),
       _storage = storage,
       _client = client,
       _delay = delay ?? Future<void>.delayed,
       _catalog = catalog;

  static final instance = StickerCacheService();
  final Future<Directory> Function() _storage;
  final http.Client Function()? _client;
  final Future<void> Function(Duration) _delay;
  final StickerCatalogService? _catalog;
  final int maxFiles, memoryEntries, memoryBytes, diskBytes;
  final Duration requestTimeout;
  final _memory = <String, CachedSticker>{};
  final _disk = <String, _Stored>{};
  final _pending = <String, _Fetch>{};
  final _ignoreLegacy = <String>{};
  final _upgrading = <String, Future<CachedSticker?>>{};
  final _waiting = Queue<Completer<void>>();
  int _active = 0, _ramSize = 0, _diskSize = 0;
  Future<Directory>? _directory;
  static final _name = RegExp(r'^([a-f0-9]{64})\.([a-f0-9]{64})\.[a-z]+$');
  static final _id = RegExp(r'^[a-zA-Z0-9_-]{1,512}$');

  Future<String?> localPathFor(String fileId) async {
    if (!_id.hasMatch(fileId)) return null;
    final key = _identity(fileId, null, null, 1);
    return (await _cached(key, fileId, 1, requireFile: true))?.file?.path;
  }

  Future<String?> ensureCached(String fileId, TelegramStickerService service) async {
    if (!_id.hasMatch(fileId)) return null;
    final path = (await fetch(fileId, telegram: service))?.file?.path;
    if (path == null || await File(path).exists()) return path;
    _forget(_identity(fileId, null, null, 1));
    return (await fetch(fileId, telegram: service))?.file?.path;
  }

  static String _identity(String ref, String? pack, String? id, int version) {
    // A sender can copy a public sticker ID. Do not let an unrelated host or
    // Drive file seed the real pack's cache. Telegram file IDs are immutable.
    final identity = !_id.hasMatch(ref) && id != null && id.isNotEmpty
        ? [version, 'catalog', pack ?? '', id, _stableSource(Uri.parse(ref))]
        : [version, 'reference', ref];
    return sha256.convert(utf8.encode(jsonEncode(identity))).toString();
  }

  static final _credentials = RegExp(
    r'^(token|sig|signature|expires|policy|key-pair-id|x-goog-.+|x-amz-.+)$',
    caseSensitive: false,
  );

  static String _stableSource(Uri uri) {
    final query = Map.of(uri.queryParametersAll)..removeWhere((key, _) => _credentials.hasMatch(key));
    return uri.replace(queryParameters: query).removeFragment().toString();
  }

  Future<CachedSticker?> _restore(String pack, String id, int version,
      TelegramStickerService? telegram, void Function(double)? onProgress) async {
    final catalog = _catalog ?? StickerCatalogService.instance;
    try {
      await catalog.load().timeout(requestTimeout);
    } on TimeoutException {
      // An earlier snapshot may still identify a valid, offline disk entry.
    }
    final url = catalog.findById(pack, id, version)?.url;
    if (url == null || url.isEmpty) return null;
    return fetch(url, stickerId: id, packId: pack, assetVersion: version,
        telegram: telegram, onProgress: onProgress);
  }

  Future<CachedSticker?> fetch(
    String reference, {
    String? stickerId,
    String? packId,
    int assetVersion = 1,
    TelegramStickerService? telegram,
    void Function(double)? onProgress,
    bool preview = false,
  }) {
    if (assetVersion < 1 || reference.length > 4096) return Future.value();
    if (reference.isEmpty && stickerId != null && stickerId.isNotEmpty) {
      if (stickerId.startsWith(TelegramStickerService.urlPrefix)) {
        reference = stickerId;
      } else if (packId != null && packId.isNotEmpty) {
        return _restore(packId, stickerId, assetVersion, telegram, onProgress);
      }
    }
    final ref = _normalize(reference);
    if (!_id.hasMatch(ref) && (ref != reference || _secureUri(ref) == null)) {
      return Future.value();
    }
    final key = _identity(ref, packId, stickerId, assetVersion);
    final active = _pending[key];
    if (active != null) {
      if (onProgress != null) active.progress.add(onProgress);
      return active.future;
    }
    final task = _Fetch();
    if (onProgress != null) task.progress.add(onProgress);
    _pending[key] = task;
    task.preview = preview;
    return task.future = _fetch(key, ref, packId, stickerId, assetVersion, telegram, task)
        .whenComplete(() { _pending.remove(key); });
  }

  static String _normalize(String reference) =>
      reference.startsWith(TelegramStickerService.urlPrefix)
          ? reference.substring(TelegramStickerService.urlPrefix.length)
          : reference;

  Future<CachedSticker?> _fetch(String key, String reference, String? pack,
      String? id, int version, TelegramStickerService? telegram, _Fetch task) async {
    final cached = await _cached(key, reference, version);
    if (cached != null) {
      if (cached.format == StickerFormat.webm && _id.hasMatch(reference) &&
          !_disk.containsKey(key) && !_upgrading.containsKey(key) &&
          _upgrading.length < 2) {
        _upgrading[key] = _transfer(key, reference, pack, id, version, telegram, _Fetch())
            .whenComplete(() { _upgrading.remove(key); });
      }
      return cached;
    }
    return _upgrading[key] ?? _transfer(key, reference, pack, id, version, telegram, task);
  }

  Future<CachedSticker?> _transfer(String key, String reference, String? pack,
      String? id, int version, TelegramStickerService? telegram, _Fetch task) async {
    if (_active >= 3) {
      final ready = Completer<void>();
      _waiting.addLast(ready);
      await ready.future;
    } else {
      _active++;
    }
    try {
      final data = await this._download(reference, pack, id, version, telegram, task);
      if (data == null) return null;
      final (format, bytes, digest) = await _decode(data);
      File? file;
      try {
        file = await _write(key, digest, data, format);
      } on Exception catch (error) {
        Logs.messages.log('Sticker persistence unavailable: ${error.runtimeType}');
      }
      if (file == null && format == StickerFormat.webm) return null;
      return _remember(CachedSticker._(key, digest, format, bytes, file));
    } on Exception catch (error) {
      Logs.messages.log('Sticker fetch failed: ${error.runtimeType}');
      return null;
    } finally {
      if (_waiting.isEmpty) {
        _active--;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }

  Future<(StickerFormat, Uint8List, String)> _decode(Uint8List data) async {
    if (data.length > 48 * 1024 ||
        (data.length >= 4 && data[0] == 0x1f && data[1] == 0x8b &&
            ByteData.sublistView(data).getUint32(data.length - 4, Endian.little) > 48 * 1024)) {
      return compute(_inspect, data, debugLabel: 'sticker-decode');
    }
    return _inspect(data);
  }

  CachedSticker _remember(CachedSticker item) {
    _forget(item._key);
    if (item.bytes.length > memoryBytes) return item;
    _memory[item._key] = item;
    _ramSize += item.bytes.length;
    while (_memory.length > memoryEntries || _ramSize > memoryBytes) {
      _forget(_memory.keys.first);
    }
    return item;
  }

  void _forget(String key) {
    _ramSize -= _memory.remove(key)?.bytes.length ?? 0;
  }

  void clearMemory() {
    _memory.clear();
    _ramSize = 0;
  }

  Future<void> invalidate(CachedSticker item) async {
    final key = item._key;
    if (_memory[key]?.digest == item.digest) _forget(key);
    if (_disk[key]?.digest == item.digest) await _evict(key);
    if (_ignoreLegacy.length >= 256) _ignoreLegacy.remove(_ignoreLegacy.first);
    _ignoreLegacy.add(key);
  }

  Future<CachedSticker?> _cached(String key, String ref, int version, {bool requireFile = false}) async {
    final warm = _memory.remove(key);
    if (warm != null) {
      _memory[key] = warm;
      if ((!requireFile && warm.format != StickerFormat.webm) ||
          (warm.file != null && await warm.file!.exists())) {
        _touch(key);
        return warm;
      }
      _forget(key);
    }
    final legacy = version == 1 && _id.hasMatch(ref) && !_ignoreLegacy.contains(key);
    if (legacy) {
      final art = ResourceScope.file('stickers', '$ref.webp');
      if (art != null) {
        final hit = await _read(key, art);
        if (hit != null) return hit;
      }
    }
    // Read legacy paths first on a cold start, even if path_provider is not
    // available. These files can belong to a signed resource or older client.
    File? old;
    if (legacy && !_disk.containsKey(key)) {
      try {
        final manifest = (await appBox()).get('sticker_local_cache');
        final path = manifest is Map ? manifest[ref] : null;
        if (path is String) old = File(DesktopStorageMigration.resolveStoredPath(path));
      } on HiveError catch (error) {
        Logs.messages.log('Legacy sticker index unavailable: ${error.runtimeType}');
      } on FileSystemException catch (error) {
        Logs.messages.log('Legacy sticker storage unavailable: ${error.runtimeType}');
      }
      if (old != null && !old.path.toLowerCase().endsWith('.webm')) {
        final hit = await _read(key, old);
        if (hit != null) return hit;
      }
    }
    try {
      await _open();
      final stored = _disk[key];
      if (stored != null) {
        final hit = await _read(key, stored.file, checksum: stored.digest);
        if (hit != null) {
          _touch(key);
          return hit;
        }
        if (identical(_disk[key], stored)) await _evict(key);
      }
    } on Exception catch (error) {
      Logs.messages.log('Sticker index unavailable: ${error.runtimeType}');
    }
    if (old == null || !old.path.toLowerCase().endsWith('.webm')) return null;
    return _read(key, old);
  }

  Future<CachedSticker?> _read(String key, File file, {String? checksum}) async {
    try {
      final size = await file.length();
      if (size <= 0 || size > _maxEncoded) return null;
      final (format, bytes, digest) = await _decode(await file.readAsBytes());
      if (checksum != null && checksum != digest) return null;
      return _remember(CachedSticker._(key, digest, format, bytes, file));
    } on Exception {
      return null;
    }
  }

  Future<Directory> _open() => _directory ??= _index().onError((Object e, StackTrace s) {
    _directory = null;
    Error.throwWithStackTrace(e, s);
  });

  Future<Directory> _index() async {
    final support = await _storage();
    final dir = await Directory(p.join(support.path, 'stickers', 'remote-v2')).create(recursive: true);
    final files = <(String, _Stored)>[];
    await for (final file in dir.list(followLinks: false)) {
      if (file is! File) continue;
      final name = p.basename(file.path);
      final match = _name.firstMatch(name);
      if (match == null) {
        if (name.endsWith('.part')) await _delete(file);
        continue;
      }
      final stat = await file.stat();
      if (stat.type != FileSystemEntityType.file) continue;
      files.add((match[1]!, _Stored(file, match[2]!, stat.size, stat.modified)));
    }
    files.sort((a, b) => a.$2.used.compareTo(b.$2.used));
    for (final (key, item) in files) {
      if (_disk.containsKey(key)) await _evict(key);
      _disk[key] = item;
      _diskSize += item.size;
    }
    await _trim();
    return dir;
  }

  void _touch(String key) {
    final item = _disk.remove(key);
    if (item == null) return;
    _disk[key] = item;
    final now = DateTime.now();
    if (now.difference(item.used) >= const Duration(minutes: 1)) {
      item.used = now;
      unawaited(item.file.setLastModified(now).then<void>((_) {}, onError: (Object _) {}));
    }
  }

  Future<File> _write(String key, String digest, Uint8List bytes, StickerFormat format) async {
    if (bytes.length > diskBytes) throw const FileSystemException('sticker_quota');
    final dir = await _open();
    final ext = switch (format) {
      StickerFormat.jpeg => 'jpg',
      StickerFormat.animatedWebp => 'webp',
      StickerFormat.lottie => bytes.first == 0x1f ? 'tgs' : 'json',
      _ => format.name,
    };
    final path = p.join(dir.path, '$key.$digest.$ext');
    final part = File('$path.part');
    final File file;
    try {
      await part.writeAsBytes(bytes, flush: true);
      file = await part.rename(path);
    } on FileSystemException {
      await _delete(part);
      rethrow;
    }
    _disk[key] = _Stored(file, digest, bytes.length, DateTime.now());
    _diskSize += bytes.length;
    await _trim();
    return file;
  }

  Future<void> _trim() async {
    while (_disk.length > maxFiles || _diskSize > diskBytes) {
      await _evict(_disk.keys.first);
    }
  }

  Future<void> _evict(String key) async {
    final entry = _disk.remove(key)!;
    _diskSize -= entry.size;
    _forget(key);
    await _delete(entry.file);
  }

  Future<void> _delete(File file) async {
    try {
      await file.delete();
    } on FileSystemException catch (error) {
      Logs.messages.log('Sticker eviction failed: ${error.runtimeType}');
    }
  }
}

class _Stored {
  _Stored(this.file, this.digest, this.size, this.used);
  final File file;
  final String digest;
  final int size;
  DateTime used;
}
