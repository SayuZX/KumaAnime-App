import 'dart:convert';
import 'dart:io';

import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

/// The path is from the private store, not the message. On desktop the shell
/// uses its extension regardless of any explicit MIME passed to OpenFile.
Future<({String mime, String? preview})?> inspectAttachment(File file, String extension) async {
  final ext = extension.toLowerCase();
  final stored = p.extension(file.path).toLowerCase();
  // Exact-byte duplicates can share a path. Only interchangeable shell
  // associations may alias, never a script, installer or unknown extension.
  bool matches(Set<String> suffixes) => suffixes.contains(stored) && suffixes.contains('.$ext');
  if (stored != '.$ext' && !matches(const {'.jpg', '.jpeg'}) &&
      !matches(const {'.txt', '.csv', '.md', '.srt', '.vtt', '.json'}) &&
      !matches(const {'.ogg', '.opus'}) && !matches(const {'.mp4', '.m4v'}) ||
      await FileSystemEntity.type(file.path, followLinks: false) != FileSystemEntityType.file) {
    return null;
  }
  final text = const {'txt', 'csv', 'md', 'json', 'srt', 'vtt'}.contains(ext);
  final handle = await file.open();
  final List<int> bytes;
  try {
    bytes = await handle.read(text ? 16385 : 512);
  } finally {
    await handle.close();
  }
  if (bytes.isEmpty) return null;
  if (text) {
    if (bytes.contains(0)) return null;
    final value = utf8.decode(bytes.length <= 16384 ? bytes : bytes.sublist(0, 16384), allowMalformed: true);
    if (value.contains('\uFFFD') && bytes.length <= 16384) return null;
    return (mime: 'text/plain', preview: bytes.length > 16384 ? '$value…' : value);
  }
  final prefix = String.fromCharCodes(bytes);
  final magic = lookupMimeType('', headerBytes: bytes);
  final zip = prefix.startsWith('PK\x03\x04') || prefix.startsWith('PK\x05\x06');
  final valid = switch (ext) {
    'pdf' => prefix.startsWith('%PDF-'),
    'docx' || 'xlsx' || 'pptx' || 'ods' || 'odt' || 'odp' || 'zip' || 'epub' => zip,
    'doc' || 'xls' || 'ppt' => prefix.startsWith('\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1'),
    'rtf' => prefix.startsWith(r'{\rtf'),
    'rar' => prefix.startsWith('Rar!\x1a\x07'),
    '7z' => prefix.startsWith('7z\xbc\xaf\x27\x1c'),
    'gz' => prefix.startsWith('\x1f\x8b'),
    'bz2' => prefix.startsWith('BZh'),
    'xz' => prefix.startsWith('\xfd7zXZ\x00'),
    'tar' => prefix.length >= 262 && prefix.startsWith('ustar', 257),
    'jpg' || 'jpeg' => magic == 'image/jpeg',
    'bmp' => prefix.startsWith('BM'),
    'tiff' => magic == 'image/tiff',
    'gif' || 'webp' || 'png' || 'heic' || 'heif' => magic == 'image/$ext',
    'mp4' || 'm4a' || 'mov' || '3gp' || 'avif' || 'm4v' => prefix.length >= 12 && prefix.startsWith('ftyp', 4),
    'mkv' || 'webm' => prefix.startsWith('\x1a\x45\xdf\xa3'),
    'avi' => prefix.length >= 12 && prefix.startsWith('RIFF') && prefix.startsWith('AVI ', 8),
    'mp3' => magic == 'audio/mpeg' || bytes.length > 1 && bytes[0] == 255 && bytes[1] & 0xe0 == 0xe0,
    'aac' => magic == 'audio/aac',
    'ogg' || 'opus' => prefix.startsWith('OggS'),
    'flac' => magic == 'audio/x-flac',
    'wav' => magic == 'audio/x-wav',
    _ => false,
  };
  if (!valid) return null;
  final mime = lookupMimeType('attachment.$ext') ?? switch (ext) {
    'opus' => 'audio/ogg',
    'm4v' => 'video/mp4',
    'rar' => 'application/vnd.rar',
    '7z' => 'application/x-7z-compressed',
    _ => null,
  };
  return mime == null ? null : (mime: mime, preview: null);
}
