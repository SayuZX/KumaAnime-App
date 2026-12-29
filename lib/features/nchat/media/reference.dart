import 'dart:convert';

import 'package:crypto/crypto.dart';

// Legacy messages require an HTTPS value. The reserved .invalid host is a
// locator only; neither bearer tokens nor decryption keys belong in a message.
const _prefix = 'https://media.nchat.invalid/v1/';
final _id = RegExp(r'^[0-9a-f]{32}$');

String mediaReference(String id) {
  if (!_id.hasMatch(id)) throw const FormatException('media_id');
  return '$_prefix$id';
}

String? mediaIdOf(String ref) {
  if (!ref.startsWith(_prefix)) return null;
  final id = ref.substring(_prefix.length);
  return _id.hasMatch(id) ? id : null;
}

String attachmentId(String owner, String room, String operation) => sha256
    .convert(utf8.encode(jsonEncode([owner, room, operation])))
    .toString()
    .substring(0, 32);
