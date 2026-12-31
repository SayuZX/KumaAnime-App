part of 'stickerCacheService.dart';

enum StickerFormat {
  png, jpeg, webp, animatedWebp, gif, lottie, webm;

  bool get animated => switch (this) {
    animatedWebp || gif || lottie || webm => true,
    _ => false,
  };
}

class CachedSticker {
  const CachedSticker._(this._key, this.digest, this.format, this.bytes, this.file);

  final String _key;
  final String digest;
  final StickerFormat format;
  final Uint8List bytes;
  final File? file;
}

const _megabyte = 1024 * 1024;
const _maxEncoded = 3 * _megabyte;
const _maxJson = 4 * _megabyte;
final _videoTrack = RegExp('V_(VP8|VP9|AV1)');

class _BoundedJson implements Sink<List<int>> {
  final data = BytesBuilder(copy: false);

  @override
  void add(List<int> chunk) {
    if (data.length + chunk.length > _maxJson) {
      throw const FormatException('oversize_tgs');
    }
    data.add(chunk);
  }

  @override
  void close() {}
}

/// Do not trust Content-Type or a gateway's .webm suffix: transparent VP9 is
/// negotiated as animated WebP. Validate before a response can enter the LRU.
(StickerFormat, Uint8List, String) _inspect(Uint8List source) {
  if (source.length < 8 || source.length > _maxEncoded) {
    throw const FormatException('sticker_size');
  }
  var bytes = source;
  if (bytes[0] == 0x1f && bytes[1] == 0x8b) {
    final output = _BoundedJson();
    gzip.decoder.startChunkedConversion(output)
      ..add(bytes)
      ..close();
    bytes = output.data.takeBytes();
  }
  final header = String.fromCharCodes(bytes, 0, math.min(64, bytes.length));
  final data = ByteData.sublistView(bytes);
  void dimensions(int width, int height) {
    if (width <= 0 || height <= 0 || width > 4096 || height > 4096 ||
        width * height > 4096 * 1024) {
      throw const FormatException('sticker_dimensions');
    }
  }

  final StickerFormat format;
  if (header.trimLeft().startsWith('{') || header.startsWith('\xef\xbb\xbf')) {
    final value = jsonDecode(utf8.decode(bytes));
    if (value is! Map || value['layers'] is! List ||
        value['w'] is! int || value['h'] is! int ||
        value['fr'] is! num || value['fr'] <= 0 || value['fr'] > 240 ||
        value['op'] is! num || value['ip'] is! num || value['op'] <= value['ip']) {
      throw const FormatException('invalid_lottie');
    }
    dimensions(value['w'], value['h']);
    format = StickerFormat.lottie;
  } else if (!identical(bytes, source)) {
    throw const FormatException('invalid_tgs');
  } else if (header.startsWith('\x89PNG\r\n\x1a\n') && bytes.length >= 45 &&
      header.startsWith('IHDR', 12) && data.getUint32(bytes.length - 8) == 0x49454e44) {
    dimensions(data.getUint32(16), data.getUint32(20));
    format = StickerFormat.png;
  } else if (header.startsWith('RIFF') && header.startsWith('WEBP', 8) &&
      bytes.length >= 26 && data.getUint32(4, Endian.little) + 8 == bytes.length) {
    if (header.startsWith('VP8X', 12) && bytes.length >= 30) {
      dimensions(
        1 + data.getUint16(24, Endian.little) + (bytes[26] << 16),
        1 + data.getUint16(27, Endian.little) + (bytes[29] << 16),
      );
      format = bytes[20] & 2 == 0 ? StickerFormat.webp : StickerFormat.animatedWebp;
    } else if (header.startsWith('VP8L', 12) && bytes[20] == 0x2f) {
      final bits = data.getUint32(21, Endian.little);
      dimensions(1 + (bits & 0x3fff), 1 + ((bits >> 14) & 0x3fff));
      format = StickerFormat.webp;
    } else if (header.startsWith('VP8 ', 12) && bytes.length >= 30) {
      dimensions(data.getUint16(26, Endian.little) & 0x3fff,
          data.getUint16(28, Endian.little) & 0x3fff);
      format = StickerFormat.webp;
    } else {
      throw const FormatException('invalid_webp');
    }
  } else if ((header.startsWith('GIF89a') || header.startsWith('GIF87a')) &&
      bytes.length > 13 && bytes.last == 0x3b) {
    dimensions(data.getUint16(6, Endian.little), data.getUint16(8, Endian.little));
    format = StickerFormat.gif;
  } else if (header.startsWith('\xff\xd8\xff') &&
      data.getUint16(bytes.length - 2) == 0xffd9) {
    format = StickerFormat.jpeg;
  } else if (header.startsWith('\x1a\x45\xdf\xa3') && header.contains('webm') &&
      bytes.length > 64 && _videoTrack.hasMatch(String.fromCharCodes(bytes, 0, math.min(8192, bytes.length)))) {
    format = StickerFormat.webm;
  } else {
    throw const FormatException('unsupported_sticker');
  }
  return (format, bytes, sha256.convert(source).toString());
}
