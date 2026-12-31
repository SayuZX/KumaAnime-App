import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_image_compress/flutter_image_compress.dart';

class ImageCompressor {
  static const int maxBytes = 2 * 1024 * 1024;

  static const maxSourceBytes = 20 * 1024 * 1024;
  static const minSourceSide = 64;

  static Future<ui.Image> decodeProfileImage(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length >= maxSourceBytes) {
      throw const FormatException('invalid_size');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        final width = descriptor.width;
        final height = descriptor.height;
        if (math.min(width, height) < minSourceSide ||
            width * height > 64000000) {
          throw const FormatException('invalid_dimensions');
        }
        final codec = await descriptor.instantiateCodec(
          targetWidth: width >= height ? math.min(width, 2560) : null,
          targetHeight: height > width ? math.min(height, 2560) : null,
        );
        try {
          return (await codec.getNextFrame()).image;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  static Future<Uint8List> cropProfileImage(
    ui.Image image,
    ui.Rect source, {
    required bool banner,
    double? aspect,
  }) async {
    final mobile = Platform.isAndroid || Platform.isIOS;
    final maxWidth = mobile ? (banner ? 1536 : 768) : (banner ? 1152 : 640);
    var width = math.min(source.width.floor(), maxWidth);
    final int height;
    if (aspect == null) {
      height = banner ? (width / 3).round() : width;
    } else {
      // Even rows keep half-integer cover ratios exact at both output caps.
      // Sample the entire viewport, including any fractional edge pixels.
      height = (width / (aspect * 2)).floor() * 2;
      width = (height * aspect).round();
    }
    if (height < 32) throw const FormatException('crop_too_small');
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xff000000), ui.BlendMode.src);
    canvas.drawImageRect(
      image,
      source,
      ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      ui.Paint()
        ..filterQuality = source.width == width && source.height == height
            ? ui.FilterQuality.none
            : ui.FilterQuality.medium,
    );
    final picture = recorder.endRecording();
    final ui.Image cropped;
    try {
      cropped = await picture.toImage(width, height);
    } finally {
      picture.dispose();
    }
    final ByteData? png;
    try {
      png = await cropped.toByteData(format: ui.ImageByteFormat.png);
    } finally {
      cropped.dispose();
    }
    if (png == null) throw const FormatException('image_encoding_failed');
    final bytes = png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
    final data = mobile
        ? await FlutterImageCompress.compressWithList(
            bytes,
            minWidth: width,
            minHeight: height,
            quality: 88,
          )
        : bytes;
    if (data.isEmpty ||
        data.length > maxBytes ||
        (aspect == null && data.length == maxBytes)) {
      throw const FormatException('invalid_size');
    }
    return data;
  }

  static Future<Uint8List?> compressUnder2MB(String path) async {
    for (final quality in [92, 85, 75, 65, 55, 45]) {
      final data = await FlutterImageCompress.compressWithFile(
        path,
        quality: quality,
        minWidth: 2048,
        minHeight: 2048,
        format: CompressFormat.jpeg,
      );
      if (data != null && data.length <= maxBytes) return data;
    }

    for (final dimension in [1440, 1080, 720]) {
      final data = await FlutterImageCompress.compressWithFile(
        path,
        quality: 60,
        minWidth: dimension,
        minHeight: dimension,
        format: CompressFormat.jpeg,
      );
      if (data != null && data.length <= maxBytes) return data;
    }

    return FlutterImageCompress.compressWithFile(
      path,
      quality: 45,
      minWidth: 512,
      minHeight: 512,
      format: CompressFormat.jpeg,
    );
  }
}
