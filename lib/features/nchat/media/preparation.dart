import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;
import 'package:video_compress/video_compress.dart';

import 'preferences.dart';

part 'preparation_image.dart';
part 'preparation_video.dart';

void _check(bool Function() active) {
  if (!active())
    throw const NovaMemberException('cancelled', 'media_cancelled');
}

String _baseName(String name) => p.windows
    .basename(name)
    .replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), '')
    .trim();

/// Only the prefix is needed for signatures. ISO media shares a container
/// across cameras and voice recorders, so the track type matters too.
Future<String> _mime(File file, String name, MessageType type) async {
  final input = await file.open();
  final Uint8List header;
  try {
    header = await input.read(math.max(16, defaultMagicNumbersMaxLength));
  } finally {
    await input.close();
  }
  if (header.isEmpty) throw const FormatException('empty_media');
  final signature = String.fromCharCodes(header);
  final detected = lookupMimeType('', headerBytes: header);
  final hint = lookupMimeType(name);
  if (signature.startsWith('OggS')) return 'audio/ogg';
  if (signature.startsWith('PK\x03\x04') &&
      !(hint?.startsWith('application/vnd.') ?? false)) {
    return 'application/zip';
  }
  if (detected == 'audio/weba' && type != MessageType.audio) {
    return hint == 'video/x-matroska' ? 'video/x-matroska' : 'video/webm';
  }
  if (header.length >= 12 && signature.startsWith('ftyp', 4)) {
    final brand = signature.substring(8, 12);
    if (brand == 'avif' || brand == 'avis') return 'image/avif';
    if (brand == 'qt  ') return 'video/quicktime';
    if (brand == 'M4A ' || type == MessageType.audio || hint == 'audio/mp4') {
      return 'audio/mp4';
    }
    if (detected == null && type == MessageType.video) return 'video/mp4';
  }
  return detected ?? hint ?? 'application/octet-stream';
}

Future<int?> _audioDuration(File source) async {
  final player = AudioPlayer();
  try {
    await player
        .setSource(DeviceFileSource(source.path))
        .timeout(const Duration(seconds: 5));
    final length = await player.getDuration();
    if (length == null || length <= Duration.zero) return null;
    return math.max(1, (length.inMilliseconds / 1000).round());
  } on Exception {
    // An unsupported audio codec can still be sent as an original attachment.
    return null;
  } finally {
    await player.dispose();
  }
}

abstract final class MediaPreparation {
  static String quality(String owner, String room, {required bool video}) =>
      switch (MediaPreferences.quality(owner, room, video: video)) {
        2 => 'original',
        1 => 'hd',
        _ => 'standard',
      };

  /// Layout hints only. Delivery still validates and measures the encoded file.
  static Future<Map<String, int>> previewMetadata(
    File source,
    MessageType type,
  ) async {
    try {
      if (type == MessageType.video) {
        final info = await _inspectVideo(source).timeout(const Duration(seconds: 10));
        return {'width': info.width, 'height': info.height};
      }
      if (type == MessageType.image || type == MessageType.gif) {
        final info = await _dimensions(source);
        return {'width': info.width, 'height': info.height};
      }
    } on Exception {
      // A failed preview must not bypass the normal outbox error/retry path.
      return const {};
    } on UnsupportedError {
      return const {};
    }
    return const {};
  }

  static Future<File> prepare(
    File source,
    Directory staging,
    ChatMessage message, {
    required bool original,
    required String room,
    required Map<String, dynamic> metadata,
    required bool Function() active,
  }) async {
    _check(active);
    final type = message.type;
    final video = type == MessageType.video;
    final image = type == MessageType.image;
    final owner = message.senderId;
    var name = _baseName(nchatFileNameOf(message));
    if (name.isEmpty || name == '.' || name == '..') {
      name = _baseName(p.basename(source.path));
    }
    var mime = await _mime(source, name, type);
    final animated = mime == 'image/gif';
    var selected = original || animated || !image && !video
        ? 'original'
        : switch (metadata['mediaQuality']) {
            'hd' => 'hd',
            'standard' => 'standard',
            'original' => 'original',
            _ => quality(owner, room, video: video),
          };
    _check(active);
    File output = source;
    final details = <String, dynamic>{};
    try {
      if (image ||
          type == MessageType.gif ||
          type == MessageType.sticker && mime.startsWith('image/')) {
        if (selected != 'original') {
          output = await _photo(
            source,
            staging,
            selected == 'hd',
            MediaPreferences.stripMetadata(owner),
            active,
          );
          mime = 'image/jpeg';
        }
        final dimensions = await _dimensions(output);
        details['width'] = dimensions.width;
        details['height'] = dimensions.height;
      } else if (video) {
        final result = await _video(source, staging, selected, active);
        output = result.file;
        if (output.path == source.path) {
          selected = 'original';
        } else {
          mime = 'video/mp4';
        }
        details['width'] = result.width;
        details['height'] = result.height;
        details['duration'] = result.seconds;
      } else if (type == MessageType.audio) {
        final recorded = nchatDurationOf(message);
        final seconds = recorded > 0 ? recorded : await _audioDuration(source);
        if (seconds != null) details['duration'] = seconds;
      }
      if (type != MessageType.file && lookupMimeType(name) != mime) {
        final ext = mime == 'image/jpeg' ? 'jpg' : extensionFromMime(mime);
        if (ext != null) name = p.setExtension(name, '.$ext');
      }
      final size = await output.length();
      if (size == 0) throw const FormatException('empty_media');
      _check(active);
      metadata.addAll({
        ...details,
        'fileName': name,
        'fileSize': size,
        'mime': mime,
        'mediaQuality': selected,
      });
      return output;
    } on Object {
      if (output.path != source.path && await output.exists())
        await output.delete();
      rethrow;
    }
  }

  static Future<Uint8List?> thumbnail(
    File file,
    ChatMessage message,
    int width,
  ) async {
    if (width <= 0) return null;
    final video = message.type == MessageType.video;
    if (!video &&
        message.type != MessageType.image &&
        message.type != MessageType.gif &&
        message.type != MessageType.sticker) {
      return null;
    }
    try {
      final frame = video ? await _cover(file) : null;
      if (video && frame == null) return null;
      final buffer = frame == null
          ? await ui.ImmutableBuffer.fromFilePath(file.path)
          : await ui.ImmutableBuffer.fromUint8List(frame);
      return await _encode(buffer, width.clamp(1, 1024), 76);
    } on Exception {
      // Unsupported or evicted previews must never invalidate the attachment.
      return null;
    } on UnsupportedError {
      return null;
    }
  }
}
