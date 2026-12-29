import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show compute;

/// The legacy pack can still be selected from NChat's font importer. Never
/// interpret arbitrary .bin files as fonts or load a pack at first launch.
abstract final class KumaFontVault {
  static const _digest =
      '89cc832185293a9619dab5227442f79f9c1d07fb8b9d6e7eceb1a37191e8493c';

  static Future<Uint8List> decodeOriginal(Uint8List bytes) =>
      compute(_decode, bytes);

  static Uint8List _decode(Uint8List bytes) {
    if (bytes.length != 8382192 ||
        sha256.convert(bytes).toString() != _digest) {
      throw const FormatException('Invalid Nova emoji pack');
    }
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] ^= 0x5A ^ (i & 0xFF) ^ ((i * 7) & 0xFF) ^ 0xA7;
    }
    return bytes;
  }
}
