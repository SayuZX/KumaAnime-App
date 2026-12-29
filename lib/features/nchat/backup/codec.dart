import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' as hashes;
import 'package:cryptography/cryptography.dart';

import 'drive.dart';

/// A random recovery key, never a user-chosen password or a chat device key.
/// Derive separate namespace and encryption keys, bound to both accounts.
class BackupKey {
  BackupKey._(this.scope, this._key, this._index);
  final String scope;
  final SecretKey _key, _index;
  static final _cipher = Xchacha20.poly1305Aead();
  static const overhead = 40;
  static const blockSize = 2 * 1024 * 1024;

  static Future<String> generate() async {
    final root = await _cipher.newSecretKey();
    try {
      return base64UrlEncode(await root.extractBytes()).replaceAll('=', '');
    } finally {
      root.destroy();
    }
  }

  static Future<BackupKey> unlock(String scope, String recovery) async {
    final encoded = recovery.trim();
    if (!RegExp(r'^[a-zA-Z0-9_-]{43}$').hasMatch(encoded)) {
      throw const BackupFailure(BackupIssue.locked);
    }
    final raw = base64Url.decode('$encoded=');
    if (base64UrlEncode(raw) != '$encoded=')
      throw const BackupFailure(BackupIssue.locked);
    final root = SecretKey(raw);
    final derive = Hkdf(hmac: Hmac.sha256(), outputLength: 32);
    Future<SecretKey> subkey(String purpose) => derive.deriveKey(
      secretKey: root,
      nonce: ascii.encode(scope),
      info: ascii.encode('nchat.drive.v1.$purpose'),
    );
    try {
      return BackupKey._(
        scope,
        await subkey('content'),
        await subkey('address'),
      );
    } finally {
      root.destroy();
      raw.fillRange(0, raw.length, 0);
    }
  }

  void destroy() {
    _key.destroy();
    _index.destroy();
  }

  Future<String> address(String digest) async {
    final mac = await Hmac.sha256().calculateMac(
      ascii.encode(digest),
      secretKey: _index,
    );
    return base64UrlEncode(mac.bytes).replaceAll('=', '');
  }

  Future<Uint8List> seal(Uint8List plain, String name) async {
    final box = await _cipher.encrypt(
      plain,
      secretKey: _key,
      aad: ascii.encode('$scope.$name'),
    );
    return box.concatenation();
  }

  Future<Uint8List> open(Uint8List wire, String name) async {
    if (wire.length <= overhead) throw invalidBackup;
    final box = SecretBox.fromConcatenation(
      wire,
      nonceLength: _cipher.nonceLength,
      macLength: _cipher.macAlgorithm.macLength,
      copy: false,
    );
    try {
      final bytes = await _cipher.decrypt(
        box,
        secretKey: _key,
        aad: ascii.encode('$scope.$name'),
      );
      return bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    } on SecretBoxAuthenticationError {
      throw invalidBackup;
    }
  }

  // Isolate.run transfers the result back by ownership. Capture only the block
  // and key here, never an HttpClient or UI/controller closure.
  Future<Uint8List> encryptBlock(Uint8List plain, String name) =>
      plain.length < 65536
      ? seal(plain, name)
      : Isolate.run(() => seal(plain, name));
  Future<Uint8List> decryptBlock(Uint8List wire, String name) =>
      wire.length < 65536
      ? open(wire, name)
      : Isolate.run(() => open(wire, name));
}

String checksum(List<int> bytes) => hashes.sha256.convert(bytes).toString();

Future<String> fileChecksum(File file) => Isolate.run(
  () async => (await hashes.sha256.bind(file.openRead()).first).toString(),
);

Future<Uint8List> encodePage(Object page) => Isolate.run(() {
  final encoded = gzip.encode(utf8.encode(jsonEncode(page)));
  return encoded is Uint8List ? encoded : Uint8List.fromList(encoded);
});

Future<Object?> decodePage(Uint8List bytes) =>
    Isolate.run(() => jsonDecode(utf8.decode(gzip.decode(bytes))));
