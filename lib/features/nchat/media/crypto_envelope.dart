part of 'encryption.dart';

final _idPattern = RegExp(r'^[0-9a-f]{32}$');
final _digestPattern = RegExp(r'^[0-9a-f]{64}$');

Uint8List _decodeBase64(Object? text, int length) {
  if (text is! String || text.length != ((length + 2) ~/ 3) * 4) _invalid();
  final Uint8List bytes;
  try {
    bytes = base64Decode(text);
  } on FormatException {
    _invalid();
  }
  if (bytes.length != length || base64Encode(bytes) != text) _invalid();
  return bytes;
}

String _text(Object? value) {
  if (value is! String || value.trim().isEmpty) _invalid();
  return value;
}

/// The same context authenticates every chunk and every recipient envelope.
/// JSON arrays keep identifiers unambiguous even if they contain delimiters.
final class _Transfer {
  _Transfer({
    required String id,
    required String room,
    required String sender,
    required String senderDevice,
    required String type,
    required this.size,
    required this.chunkSize,
  }) {
    if (!_idPattern.hasMatch(id) ||
        size <= 0 ||
        chunkSize <= 0 ||
        chunkSize > 4 * 1024 * 1024) {
      _invalid();
    }
    _context = sha256
        .convert(
          utf8.encode(
            jsonEncode([
              'nchat.media.v1',
              id,
              _text(room),
              _text(sender),
              senderDevice,
              _text(type),
              size,
              chunkSize,
            ]),
          ),
        )
        .toString();
  }

  final int size;
  final int chunkSize;
  late final String _context;

  Uint8List aad(int index) => utf8.encode('$_context:$index');

  Digest binding(String digest, String uid, String device) =>
      sha256.convert(utf8.encode(jsonEncode([_context, digest, uid, device])));
}

nacl.Box _box(MediaIdentity local, Uint8List peer) {
  // Box applies HSalsa20 internally. Enforce the RFC 7748 all-zero check
  // before that step, since this library does not reject such inputs itself.
  final shared = TweetNaCl.crypto_scalarmult(
    Uint8List(32),
    local._privateKey.asTypedList,
    peer,
  );
  final invalid = TweetNaCl.crypto_verify_32(shared, Uint8List(32)) == 0;
  shared.fillRange(0, shared.length, 0);
  if (invalid) _invalid();
  return nacl.Box(
    myPrivateKey: local._privateKey,
    theirPublicKey: nacl.PublicKey(peer),
  );
}

/// Box plaintext: 32 bytes each of binding, content key, checksum and receipt.
/// Its external form is NaCl's nonce followed by the authenticated ciphertext.
final class _Envelope {
  _Envelope._(this.transfer, this.digest, this._bytes);

  final _Transfer transfer;
  final String digest;
  final Uint8List _bytes;
  Uint8List get key => Uint8List.sublistView(_bytes, 32, 64);
  Digest get checksum => Digest(Uint8List.sublistView(_bytes, 64, 96));
  Uint8List get receipt => Uint8List.sublistView(_bytes, 96);
  void destroy() => _bytes.fillRange(0, _bytes.length, 0);

  static Map<String, dynamic> seal(
    _Transfer transfer,
    MediaIdentity sender,
    Map<String, dynamic> recipient,
    SecretKeyData key,
    Digest checksum,
    String digest,
  ) {
    final uid = _text(recipient['uid']);
    final peer = _decodeBase64(recipient['publicKey'], 32);
    final device = sha256.convert(peer).toString();
    if (device != recipient['device'] || device == sender.device) _invalid();
    final box = _box(sender, peer);
    final packet = Uint8List(128)
      ..setRange(0, 32, transfer.binding(digest, uid, device).bytes)
      ..setRange(32, 64, key.bytes)
      ..setRange(64, 96, checksum.bytes);
    final receipt = Uint8List.sublistView(packet, 96);
    fillBytesWithSecureRandom(receipt);
    try {
      return {
        'uid': uid,
        'device': device,
        'box': base64Encode(box.encrypt(packet)),
        'receiptHash': sha256.convert(receipt).toString(),
      };
    } finally {
      packet.fillRange(0, packet.length, 0);
    }
  }

  factory _Envelope.open(
    Map<String, dynamic> grant,
    String owner,
    MediaIdentity recipient,
  ) {
    final size = grant['size'];
    final chunkSize = grant['chunkSize'];
    final digest = _text(grant['digest']);
    if (size is! int || chunkSize is! int || !_digestPattern.hasMatch(digest)) {
      _invalid();
    }
    final peer = _decodeBase64(grant['senderKey'], 32);
    final transfer = _Transfer(
      id: _text(grant['id']),
      room: _text(grant['room']),
      sender: _text(grant['sender']),
      senderDevice: sha256.convert(peer).toString(),
      type: _text(grant['type']),
      size: size,
      chunkSize: chunkSize,
    );
    final encrypted = nacl.EncryptedMessage.fromList(
      _decodeBase64(grant['box'], 168),
    );
    final Uint8List bytes;
    try {
      bytes = _box(recipient, peer).decrypt(encrypted);
    } on String {
      // PineNaCl throws a String on authentication failure.
      _invalid();
    }
    final binding = transfer.binding(digest, owner, recipient.device);
    if (Digest(Uint8List.sublistView(bytes, 0, 32)) != binding) {
      bytes.fillRange(0, bytes.length, 0);
      _invalid();
    }
    return _Envelope._(transfer, digest, bytes);
  }
}
