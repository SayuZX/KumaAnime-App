import 'dart:convert';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';

import 'verification.dart';

/// Only the device holds the random key. Nova holds the sealed credential for
/// at most one hour and returns it only with a fresh mailbox proof for this UID.
abstract final class RegistrationSession {
  static final _cipher = Xchacha20.poly1305Aead();

  static String id(String key) =>
      base64UrlEncode(sha256.convert(base64Url.decode(key)).bytes)
          .replaceAll('=', '');

  static List<int> _context(String owner, String email) =>
      utf8.encode(jsonEncode(['nova.registration.v1', owner, email]));

  static Future<({String key, String envelope})> seal(
    String owner,
    String email,
    String password,
  ) async {
    final secret = await _cipher.newSecretKey();
    final bytes = utf8.encode(password);
    try {
      final box = await _cipher.encrypt(
        bytes,
        secretKey: secret,
        aad: _context(owner, email),
      );
      return (
        key: base64UrlEncode(await secret.extractBytes()),
        envelope: base64UrlEncode(box.concatenation()),
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
      secret.destroy();
    }
  }

  static Future<String> open(
    String owner,
    String email,
    String key,
    String envelope,
  ) async {
    const invalid = RegistrationFailure('registration-expired');
    final secret = SecretKey(base64Url.decode(key));
    try {
      final wire = base64Url.decode(envelope);
      if (wire.length <= _cipher.nonceLength + _cipher.macAlgorithm.macLength) {
        throw invalid;
      }
      final box = SecretBox.fromConcatenation(
        wire,
        nonceLength: _cipher.nonceLength,
        macLength: _cipher.macAlgorithm.macLength,
        copy: false,
      );
      final bytes = await _cipher.decrypt(
        box,
        secretKey: secret,
        aad: _context(owner, email),
      );
      try {
        return utf8.decode(bytes);
      } finally {
        bytes.fillRange(0, bytes.length, 0);
      }
    } on SecretBoxAuthenticationError {
      throw invalid;
    } on FormatException {
      throw invalid;
    } finally {
      secret.destroy();
    }
  }
}
