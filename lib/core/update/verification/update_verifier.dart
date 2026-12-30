import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' show sha256;
import 'package:cryptography/cryptography.dart';

import '../models/manifest.dart';
import '../models/update_state.dart';

class UpdateVerifier {
  UpdateVerifier({
    required this.origin,
    this.internalOrigin,
    String publicKey = const String.fromEnvironment(
      'NOVA_UPDATE_PUBLIC_KEY',
      defaultValue: 'VEAQyQbAki7Ok9N/qnyyoEXQQ/1r1lvLDU53V8pflKE=',
    ),
  }) : _key = SimplePublicKey(
         base64Decode(publicKey),
         type: KeyPairType.ed25519,
       );

  static const maxEnvelope = 4 << 20;
  final Uri origin;
  final Uri? internalOrigin;
  Uri originFor(String channel) =>
      channel == 'internal' ? internalOrigin ?? origin : origin;
  final SimplePublicKey _key;
  final _algorithm = Ed25519();

  Future<UpdateManifest> verify(Uint8List envelope, String channel) async {
    if (envelope.length > maxEnvelope) throw const UpdateFailure('manifest');
    try {
      final json = jsonDecode(utf8.decode(envelope)) as Map;
      final bytes = base64Decode(json['payload']);
      final signature = base64Decode(json['signature']);
      if (signature.length != 64 ||
          _key.bytes.length != 32 ||
          !await _algorithm.verify(
            bytes,
            signature: Signature(signature, publicKey: _key),
          )) {
        throw const UpdateFailure('verification');
      }
      final payload = jsonDecode(utf8.decode(bytes)) as Map;
      return UpdateManifest.parseVerified(
        payload,
        channel,
        originFor(channel),
        envelope,
        sha256.convert(bytes).toString(),
      );
    } on FormatException {
      throw const UpdateFailure('manifest');
    } on TypeError {
      throw const UpdateFailure('manifest');
    } on ArgumentError {
      throw const UpdateFailure('verification');
    }
  }

  Future<void> verifyPatchSignature(DeltaPatch patch) async {
    final hash = patch.file.sha256;
    final bytes = Uint8List(32);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = int.parse(hash.substring(2 * i, 2 * i + 2), radix: 16);
    }
    if (!await _algorithm.verify(
      bytes,
      signature: Signature(base64Decode(patch.signature), publicKey: _key),
    ))
      throw const UpdateFailure('verification');
  }

  static Future<String> digest(File file) => Isolate.run(
    () async => (await sha256.bind(file.openRead()).single).toString(),
  );

  static Future<bool> matches(File file, UpdateFile expected) async {
    if (!await file.exists() || await file.length() != expected.size)
      return false;
    return await digest(file) == expected.sha256;
  }
}
