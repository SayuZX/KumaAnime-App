import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:path_provider/path_provider.dart';

abstract final class GalleryWallpaper {
  static final _filename = RegExp(r'^[a-f0-9]{64}\.jpg$');
  static final _owner = RegExp(r'^[A-Za-z0-9_-]+$');

  static Future<File?> file(String filename, String? uid) async {
    if (!_filename.hasMatch(filename) || uid == null || !_owner.hasMatch(uid))
      return null;
    final root = await getApplicationSupportDirectory();
    if (uid != NChatSettings.instance.owner) return null;
    return File('${root.path}/nchat-wallpapers/$uid/$filename');
  }

  static Future<Uint8List?> pick({required bool compact}) async {
    final pixels = compact
        ? NChatTokens.wallpaperCompactPixels
        : NChatTokens.wallpaperPixels;
    final source = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: pixels.toDouble(),
      maxHeight: pixels.toDouble(),
      requestFullMetadata: false,
    );
    if (source == null) return null;
    final bytes = await FlutterImageCompress.compressWithFile(
      source.path,
      minWidth: pixels,
      minHeight: pixels,
      quality: NChatTokens.wallpaperQuality,
      keepExif: false,
    );
    if (bytes == null || bytes.isEmpty) throw const FormatException();
    return bytes;
  }

  static Future<String> save(Uint8List data, String? uid) async {
    final name = '${sha256.convert(data)}.jpg';
    final target = await file(name, uid);
    if (target == null) throw const FileSystemException();
    if (await target.exists() && await target.length() == data.length)
      return name;
    await target.parent.create(recursive: true);
    final staged = File('${target.path}.part');
    try {
      await staged.writeAsBytes(data, flush: true);
      await staged.rename(target.path);
      return name;
    } finally {
      if (await staged.exists()) await staged.delete();
    }
  }
}
