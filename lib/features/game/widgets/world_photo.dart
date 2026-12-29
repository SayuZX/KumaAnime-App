import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

const worldPhotoMaxChars = 2796204;

Uint8List decodeWorldPhoto(Object? encoded) {
  if (encoded is! String || encoded.length > worldPhotoMaxChars) {
    throw const FormatException('invalid_world_photo');
  }
  final bytes = base64Decode(encoded);
  if (bytes.length < 4 ||
      bytes.length > 2 * 1024 * 1024 ||
      bytes[0] != 0xff ||
      bytes[1] != 0xd8 ||
      bytes[bytes.length - 2] != 0xff ||
      bytes.last != 0xd9) {
    throw const FormatException('invalid_world_photo');
  }
  return bytes;
}

Future<void> shareWorldPhoto(BuildContext context, Uint8List bytes) async {
  final size = MediaQuery.sizeOf(context);
  final origin = Rect.fromCenter(
    center: size.center(Offset.zero),
    width: 1,
    height: 1,
  );
  await SharePlus.instance.share(
    ShareParams(
      files: [XFile.fromData(bytes, mimeType: 'image/jpeg')],
      fileNameOverrides: [
        'Nova-World-${DateTime.now().millisecondsSinceEpoch}.jpg',
      ],
      sharePositionOrigin: origin,
    ),
  );
}
