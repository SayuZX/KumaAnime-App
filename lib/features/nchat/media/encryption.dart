import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/helpers.dart' show fillBytesWithSecureRandom;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pinenacl/tweetnacl.dart' show TweetNaCl;
import 'package:pinenacl/x25519.dart' as nacl;

part 'crypto_envelope.dart';
part 'crypto_file.dart';

final class MediaIdentity {
  MediaIdentity._(this._privateKey, this.proof)
    : publicKey = base64Encode(_privateKey.publicKey),
      device = sha256.convert(_privateKey.publicKey).toString();

  final nacl.PrivateKey _privateKey;
  final String proof;
  final String publicKey;
  final String device;

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
    mOptions: MacOsOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  static final _pending = <String, Future<MediaIdentity>>{};
  static ({String owner, MediaIdentity identity})? _current;

  static Future<MediaIdentity> load(String owner) {
    if (owner.trim().isEmpty) {
      return Future.error(ArgumentError('Missing media account'));
    }
    final cached = _current;
    if (cached != null && cached.owner == owner) {
      return Future.value(cached.identity);
    }
    return _pending.putIfAbsent(owner, () => _load(owner));
  }

  static Future<MediaIdentity> _load(String owner) async {
    try {
      final account = sha256.convert(utf8.encode(owner));
      final key = 'nchat.media.identity.v1.$account';
      var stored = await _storage.read(key: key);
      if (stored == null) {
        // Write both secrets together so a restart cannot split a device/proof pair.
        final record = Uint8List(96)..setRange(64, 96, account.bytes);
        fillBytesWithSecureRandom(Uint8List.sublistView(record, 0, 64));
        stored = base64Encode(record);
        record.fillRange(0, record.length, 0);
        await _storage.write(key: key, value: stored);
      }
      final identity = await Isolate.run(() => _decode(stored!, account));
      _current = (owner: owner, identity: identity);
      return identity;
    } finally {
      _pending.remove(owner);
    }
  }

  static MediaIdentity _decode(String stored, Digest account) {
    final bytes = _decodeBase64(stored, 96);
    try {
      if (Digest(Uint8List.sublistView(bytes, 64)) != account) _invalid();
      return MediaIdentity._(
        nacl.PrivateKey(bytes.sublist(0, 32)),
        Digest(Uint8List.sublistView(bytes, 32, 64)).toString(),
      );
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }
}

abstract final class MediaCipher {
  static Future<Map<String, dynamic>> seal(
    File source,
    File destination, {
    required int chunkSize,
    required String id,
    required String room,
    required String owner,
    required String type,
    required List<Map<String, dynamic>> devices,
    required bool Function() active,
    required void Function(double) progress,
  }) async {
    _checkActive(active);
    final sender = await MediaIdentity.load(owner);
    return _transform(
      source,
      destination,
      (output, port) => _seal(
        source,
        output,
        port,
        sender,
        devices,
        id: id,
        room: room,
        owner: owner,
        type: type,
        chunkSize: chunkSize,
      ),
      active,
      progress,
    );
  }

  static Future<String> open(
    File source,
    File destination,
    Map<String, dynamic> grant, {
    required String owner,
    required bool Function() active,
    required void Function(double) progress,
  }) async {
    _checkActive(active);
    final recipient = await MediaIdentity.load(owner);
    final result = await _transform(
      source,
      destination,
      (output, port) => _open(source, output, port, grant, owner, recipient),
      active,
      progress,
    );
    return result['checksum'] as String;
  }

  /// Recover an authenticated receipt for an already persisted download, even
  /// after a restart. The coordinator must not acknowledge before persistence.
  static Future<String> receipt(
    String owner,
    Map<String, dynamic> grant,
  ) async {
    final recipient = await MediaIdentity.load(owner);
    return Isolate.run(() {
      final envelope = _Envelope.open(grant, owner, recipient);
      try {
        return Digest(envelope.receipt).toString();
      } finally {
        envelope.destroy();
      }
    });
  }
}

Never _invalid() => throw const FormatException('Invalid media');

void _checkActive(bool Function() active) {
  if (!active()) throw StateError('cancelled');
}
