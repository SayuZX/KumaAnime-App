part of 'preparation.dart';

typedef _Size = ({int width, int height});

Future<T> _withDescriptor<T>(
  ui.ImmutableBuffer buffer,
  FutureOr<T> Function(ui.ImageDescriptor) read,
) async {
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      if (descriptor.width <= 0 || descriptor.height <= 0) {
        throw const FormatException('invalid_image');
      }
      return await read(descriptor);
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

Future<_Size> _dimensions(File file) async => _withDescriptor(
  await ui.ImmutableBuffer.fromFilePath(file.path),
  (image) => (width: image.width, height: image.height),
);

_Size _fit(int width, int height, int edge) {
  final scale = math.min(1.0, edge / math.max(width, height));
  return (
    width: math.max(1, (width * scale).round()),
    height: math.max(1, (height * scale).round()),
  );
}

Future<Uint8List> _encode(
  ui.ImmutableBuffer buffer,
  int edge,
  int quality, {
  File? preserveExif,
}) async {
  final pixels = await _withDescriptor(buffer, (image) async {
    final size = _fit(image.width, image.height, edge);
    final codec = await image.instantiateCodec(
      targetWidth: size.width,
      targetHeight: size.height,
    );
    try {
      final frame = (await codec.getNextFrame()).image;
      try {
        final bytes = await frame.toByteData(
          format: ui.ImageByteFormat.rawStraightRgba,
        );
        if (bytes == null) throw const FormatException('image_decode_failed');
        return (
          width: frame.width,
          height: frame.height,
          bytes: TransferableTypedData.fromList([bytes]),
        );
      } finally {
        frame.dispose();
      }
    } finally {
      codec.dispose();
    }
  });
  return Isolate.run(() async {
    final image = img.Image.fromBytes(
      width: pixels.width,
      height: pixels.height,
      bytes: pixels.bytes.materialize(),
      numChannels: 4,
    );
    if (preserveExif != null) {
      // JPEG APP1 segments have 16-bit lengths. Never read a large photo into
      // Dart just to transfer a camera's EXIF header.
      final handle = await preserveExif.open();
      try {
        final exif = img.decodeJpgExif(await handle.read(128 * 1024));
        if (exif != null) {
          exif.imageIfd.orientation = 1;
          image.exif = exif;
        }
      } finally {
        await handle.close();
      }
    }
    return img.encodeJpg(image, quality: quality);
  });
}

Future<File> _photo(
  File source,
  Directory staging,
  bool hd,
  bool strip,
  bool Function() active,
) async {
  final edge = hd ? 2560 : 1280;
  final quality = hd ? 91 : 80;
  final destination = File(p.join(staging.path, 'photo.jpg'));
  if (p.equals(destination.path, source.path))
    throw const FormatException('invalid_staging');
  await staging.create(recursive: true);
  try {
    if (Platform.isAndroid || Platform.isIOS) {
      final original = await _dimensions(source);
      final target = _fit(original.width, original.height, edge);
      final ratio = math.max(original.width, original.height) ~/ edge;
      _check(active);
      final result = await FlutterImageCompress.compressAndGetFile(
        source.path,
        destination.path,
        minWidth: target.width,
        minHeight: target.height,
        inSampleSize: ratio < 2 ? 1 : 1 << (ratio.bitLength - 1),
        quality: quality,
        keepExif: !strip,
        numberOfRetries: 1,
      );
      if (result == null) throw const FormatException('image_encode_failed');
    } else {
      final jpeg = await _encode(
        await ui.ImmutableBuffer.fromFilePath(source.path),
        edge,
        quality,
        preserveExif: strip ? null : source,
      );
      _check(active);
      await destination.writeAsBytes(jpeg, flush: true);
    }
    return destination;
  } on Object {
    if (await destination.exists()) await destination.delete();
    rethrow;
  }
}
