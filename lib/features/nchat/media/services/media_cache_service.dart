import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

typedef MediaStamp = ({int size, DateTime modified, DateTime changed});

Future<MediaStamp?> mediaStamp(File file) async {
  if (await FileSystemEntity.type(file.path, followLinks: false) !=
      FileSystemEntityType.file) {
    return null;
  }
  final stat = await file.stat();
  if (stat.type != FileSystemEntityType.file || stat.size <= 0) return null;
  return (size: stat.size, modified: stat.modified, changed: stat.changed);
}

/// Legacy CDNs sometimes return a successful login/error page or a truncated
/// movie with no declared size. Check ISO box boundaries without reading the
/// video payload into memory. For other containers, check the signature and
/// leave decoding to the native player.
Future<bool> _video(File file, int size) async {
  if (size < 12) return false;
  final input = await file.open();
  try {
    final first = await input.read(32);
    if (first.length < 12) return false;
    final prefix = String.fromCharCodes(first);
    if (prefix.startsWith('RIFF')) {
      return prefix.startsWith('AVI ', 8) &&
          ByteData.sublistView(first).getUint32(4, Endian.little) + 8 <= size;
    }
    if (!const {
      'ftyp',
      'free',
      'skip',
      'wide',
      'mdat',
      'moov',
      'uuid',
    }.contains(String.fromCharCodes(first, 4, 8))) {
      return prefix.startsWith('\x1a\x45\xdf\xa3') || // Matroska / WebM
          prefix.startsWith('OggS') ||
          prefix.startsWith('FLV\x01') ||
          prefix.startsWith('\x30\x26\xb2\x75') || // ASF
          prefix.startsWith('\x00\x00\x01') || // MPEG
          prefix.startsWith('\x00\x00\x00\x01') ||
          first[0] == 0x47 && size >= 188 && size % 188 == 0;
    }
    var movie = false;
    var media = false;
    var offset = 0;
    while (offset < size) {
      if (offset > 0) input.setPositionSync(offset);
      final bytes = offset == 0 ? first : input.readSync(16);
      if (bytes.length < 8) return false;
      final header = ByteData.sublistView(bytes);
      var length = header.getUint32(0);
      var minimum = 8;
      if (length == 1) {
        if (bytes.length < 16) return false;
        length = header.getUint64(8);
        minimum = 16;
      } else if (length == 0) {
        length = size - offset;
      }
      if (length < minimum || length > size - offset) return false;
      final type = String.fromCharCodes(bytes, 4, 8);
      if (type == 'moov' && length > minimum) movie = true;
      if (type == 'mdat' && length > minimum) media = true;
      offset += length;
    }
    return movie && media;
  } finally {
    await input.close();
  }
}

/// The worker captures only the path and primitives, never the Hive index or
/// a UI callback. Hashing is streamed even for the largest legacy attachment.
Future<String?> mediaChecksum(String path, int size, {required bool video}) =>
    Isolate.run(() async {
      final file = File(path);
      if (video && !await _video(file, size)) return null;
      return (await sha256.bind(file.openRead()).single).toString();
    });
