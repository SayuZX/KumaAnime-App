import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/helpers.dart' show fillBytesWithSecureRandom;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Firebase rotates ID tokens but doesn't expose a stable, per-login session ID.
/// The gateway matches this installation proof *and* the verified auth_time.
/// Public device handles, push IDs and media keys must never grant access.
abstract final class NovaSessionKey {
  static const _vault = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static String? _owner;
  static Future<Map<String, String>>? _pending;

  static Future<Map<String, String>> headers(User? user) {
    if (user == null || user.isAnonymous) return Future.value(const {});
    final uid = user.uid;
    if (_owner != uid) {
      _owner = uid;
      _pending = null;
    }
    return _pending ??= _load(uid);
  }

  static String _name(String uid) =>
      'nova.session.v1.${sha256.convert(utf8.encode(uid))}';

  static Future<void> retire(String uid) async {
    if (_owner == uid) {
      _pending = null;
      _owner = null;
    }
    await _vault.delete(key: _name(uid));
  }

  static Future<Map<String, String>> _load(String uid) async {
    try {
      final name = _name(uid);
      var secret = await _vault.read(key: name);
      if (secret == null) {
        final bytes = Uint8List(32);
        fillBytesWithSecureRandom(bytes);
        secret = base64Url.encode(bytes);
        await _vault.write(key: name, value: secret);
      }
      return Map.unmodifiable({'X-Nova-Session': secret});
    } on Exception {
      if (_owner == uid) _pending = null;
      rethrow;
    }
  }
}
