import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// Entries use a content digest or a digest of the manifest URI. Last access
/// controls eviction, not freshness; an offline read must never extend the TTL.
class NovaCosmeticCacheManager with WidgetsBindingObserver {
  NovaCosmeticCacheManager({
    Directory? directory,
    this.memoryLimit = 12 << 20,
    this.diskLimit = 96 << 20,
  }) : _directory = directory {
    WidgetsBinding.instance.addObserver(this);
  }

  final int memoryLimit, diskLimit;
  final Directory? _directory;
  final _memory = LinkedHashMap<String, ({Uint8List data, DateTime expires})>();
  final _disk = LinkedHashMap<String, ({DateTime stored, int bytes})>();
  int _ramBytes = 0, _diskBytes = 0;
  Future<Directory?>? _ready;
  Future<void> _writes = Future.value();

  Future<Directory?> _open() async {
    try {
      final dir =
          _directory ??
          Directory(
            '${(await getTemporaryDirectory()).path}/nova-cosmetics-v31',
          );
      await dir.create(recursive: true);
      final files = <({String key, FileStat stat})>[];
      final valid = RegExp(r'^[a-f0-9]{64}$');
      await for (final file in dir.list(followLinks: false)) {
        final key = file.uri.pathSegments.last;
        if (file is! File || !valid.hasMatch(key)) continue;
        final stat = await file.stat();
        if (stat.type == FileSystemEntityType.file)
          files.add((key: key, stat: stat));
      }
      files.sort((a, b) => a.stat.accessed.compareTo(b.stat.accessed));
      for (final file in files) {
        _disk[file.key] = (stored: file.stat.modified, bytes: file.stat.size);
        _diskBytes += file.stat.size;
      }
      await _trim(dir);
      return dir;
    } on Exception catch (error) {
      debugPrint('Cosmetics disk cache unavailable: ${error.runtimeType}');
      return null;
    }
  }

  Future<void> _trim(Directory dir) async {
    while (_diskBytes > diskLimit && _disk.isNotEmpty) {
      final key = _disk.keys.first;
      final file = File('${dir.path}/$key');
      if (await file.exists()) await file.delete();
      _diskBytes -= _disk.remove(key)!.bytes;
    }
  }

  Uint8List? hot(String key) {
    final entry = _memory.remove(key);
    if (entry == null) return null;
    if (!entry.expires.isAfter(DateTime.now())) {
      _ramBytes -= entry.data.length;
      return null;
    }
    _memory[key] = entry;
    _touch(key);
    return entry.data;
  }

  void _touch(String key) {
    final entry = _disk.remove(key);
    if (entry != null) _disk[key] = entry;
  }

  void remember(String key, Uint8List data) {
    _ramBytes -= _memory.remove(key)?.data.length ?? 0;
    if (data.length > memoryLimit) return;
    while (_ramBytes + data.length > memoryLimit) {
      _ramBytes -= _memory.remove(_memory.keys.first)!.data.length;
    }
    _memory[key] = (
      data: data,
      expires: DateTime.now().add(const Duration(minutes: 30)),
    );
    _ramBytes += data.length;
  }

  Future<({Uint8List data, DateTime stored})?> read(
    String key,
    int maxBytes,
  ) async {
    final dir = await (_ready ??= _open());
    final row = _disk[key];
    if (dir == null || row == null || row.bytes > maxBytes) return null;
    try {
      final file = File('${dir.path}/$key');
      final bytes = await file.readAsBytes();
      _touch(key);
      return (data: bytes, stored: row.stored);
    } on FileSystemException {
      return null;
    }
  }

  Future<void> put(String key, Uint8List data) {
    if (data.length > diskLimit) return Future.value();
    return _writes = _writes.then((_) async {
      final dir = await (_ready ??= _open());
      if (dir == null) return;
      try {
        final path = '${dir.path}/$key';
        final temp = await File('$path.part').writeAsBytes(data);
        await temp.rename(path);
        _diskBytes -= _disk.remove(key)?.bytes ?? 0;
        _diskBytes += data.length;
        _disk[key] = (stored: DateTime.now(), bytes: data.length);
        await _trim(dir);
      } on FileSystemException catch (error) {
        debugPrint('Cosmetics disk write: ${error.osError?.errorCode}');
      }
    });
  }

  @override
  void didHaveMemoryPressure() {
    _memory.clear();
    _ramBytes = 0;
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    didHaveMemoryPressure();
  }
}
