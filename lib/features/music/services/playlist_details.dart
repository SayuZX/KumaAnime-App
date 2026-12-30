import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';

/// The picker returns a temporary file. Keep only a resized, metadata-free
/// image and a relative key (iOS may relocate the app container on update).
class MusicPlaylistDetails extends ChangeNotifier {
  MusicPlaylistDetails(this._storage, {Future<Directory> Function()? support})
    : _support = support ?? getApplicationSupportDirectory {
    final saved = _storage.get(_key);
    if (saved is! Map) return;
    for (final entry in saved.entries) {
      final name = entry.key;
      final value = entry.value;
      if (name is! String || value is! Map) continue;
      if (value['favorite'] == true) _favorites.add(name);
      final file = value['cover'];
      if (file is String && _filename.hasMatch(file)) _covers[name] = file;
    }
    if (_covers.isNotEmpty) unawaited(_restore());
  }

  static const _key = 'music.library.playlistDetails';
  static final _filename = RegExp(r'^cover-[0-9]+\.png$');
  final Box _storage;
  final Future<Directory> Function() _support;
  final _favorites = <String>{};
  final _covers = <String, String>{};
  final _pending = <String, Object>{};
  Directory? _directory;
  bool _disposed = false;
  bool storageFailed = false;

  Future<Directory> _root() async => _directory ??= Directory(
    path.join((await _support()).path, 'music-covers'),
  );

  Future<void> _restore() async {
    try {
      await _root();
    } on Exception {
      storageFailed = true;
    }
    if (!_disposed) notifyListeners();
  }

  String? cover(String name) {
    final file = _covers[name];
    final root = _directory;
    return file == null || root == null ? null : path.join(root.path, file);
  }

  bool isFavorite(String name) => _favorites.contains(name);

  void toggleFavorite(String name) {
    if (!_favorites.remove(name)) _favorites.add(name);
    unawaited(_save());
  }

  void rename(String previous, String name) {
    _pending.remove(previous);
    final file = _covers.remove(previous);
    final favorite = _favorites.remove(previous);
    if (file == null && !favorite) return;
    if (file != null) _covers[name] = file;
    if (favorite) _favorites.add(name);
    unawaited(_save());
  }

  void duplicateCover(String original, String name) {
    final file = _covers[original];
    if (file == null) return;
    _covers[name] = file;
    unawaited(_save());
  }

  void delete(String name) {
    _pending.remove(name);
    final file = _covers.remove(name);
    if (!_favorites.remove(name) && file == null) return;
    unawaited(_save(discard: file));
  }

  Future<void> removeCover(String name) async {
    _pending.remove(name);
    final file = _covers.remove(name);
    if (file != null) await _save(discard: file);
  }

  Future<void> setCover(String name, Uint8List bytes) async {
    final request = _pending[name] = Object();
    try {
      final data = await _encode(bytes);
      if (_pending[name] == request) await _storeCover(name, data, request);
    } finally {
      if (_pending[name] == request) _pending.remove(name);
    }
  }

  Future<Uint8List> _encode(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodecWithSize(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) => ui.TargetImageSize(
        width: width >= height && width > 960 ? 960 : null,
        height: height > width && height > 960 ? 960 : null,
      ),
    );
    late final ui.Image frame;
    try {
      frame = (await codec.getNextFrame()).image;
    } finally {
      codec.dispose();
    }
    final ByteData? data;
    try {
      data = await frame.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      frame.dispose();
    }
    if (data == null) throw const FormatException('Invalid cover');
    return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  }

  Future<void> _storeCover(String name, Uint8List data, Object request) async {
    final root = await _root();
    await root.create(recursive: true);
    final file = 'cover-${DateTime.now().microsecondsSinceEpoch}.png';
    final output = File(path.join(root.path, file));
    await output.create(exclusive: true);
    try {
      await output.writeAsBytes(data, flush: true);
    } on FileSystemException {
      await _discard(file);
      rethrow;
    }
    if (_pending[name] != request) return _discard(file);
    final previous = _covers[name];
    _covers[name] = file;
    await _save(discard: previous);
  }

  Future<void> _save({String? discard}) async {
    final value = {
      for (final name in {..._favorites, ..._covers.keys})
        name: {
          if (_favorites.contains(name)) 'favorite': true,
          if (_covers[name] case final file?) 'cover': file,
        },
    };
    notifyListeners();
    try {
      await _storage.put(_key, value);
    } on Exception {
      storageFailed = true;
      if (!_disposed) notifyListeners();
      return;
    }
    if (storageFailed && !_disposed) {
      storageFailed = false;
      notifyListeners();
    }
    if (discard != null && !_covers.containsValue(discard)) {
      await _discard(discard);
    }
  }

  Future<void> _discard(String file) async {
    try {
      final root = await _root();
      await File(path.join(root.path, file)).delete();
    } on FileSystemException {
      // A deleted or externally cleared file is no longer referenced.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _pending.clear();
    super.dispose();
  }
}
