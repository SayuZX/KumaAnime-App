import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/services.dart' show MethodChannel;
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:image/image.dart' as img;
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:mime/mime.dart';
import 'package:path/path.dart' as p;

import 'editor/video_edit.dart';
import 'preferences.dart';
import 'services/video_source.dart';

part 'preparation_image.dart';
part 'preparation_video.dart';

void _check(bool Function() active) {
  if (!active())
    throw const NovaMemberException('cancelled', 'media_cancelled');
}

Future<File> _destination(File source, Directory staging, String name) async {
  final file = File(p.join(staging.path, name));
  await staging.create(recursive: true);
  if (p.equals(source.path, file.path) ||
      await FileSystemEntity.isLink(file.path)) {
    throw const FormatException('invalid_staging');
  }
  if (await file.exists()) {
    if (await FileSystemEntity.identical(source.path, file.path)) {
      throw const FormatException('invalid_staging');
    }
    await file.delete();
  }
  return file;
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
  if (signature.startsWith('\x1a\x45\xdf\xa3')) {
    if (type == MessageType.audio) return 'audio/webm';
    return hint == 'video/x-matroska' ? 'video/x-matroska' : 'video/webm';
  }
  if (header.length >= 12 &&
      signature.startsWith('RIFF') &&
      signature.startsWith('AVI ', 8)) {
    return 'video/x-msvideo';
  }
  if (header.length >= 12 && signature.startsWith('ftyp', 4)) {
    final brand = signature.substring(8, 12);
    if (brand == 'avif' || brand == 'avis') return 'image/avif';
    if (const {'heic', 'heix', 'hevc', 'hevx'}.contains(brand))
      return 'image/heic';
    if (brand == 'mif1' || brand == 'msf1') return 'image/heif';
    if (type == MessageType.audio || brand == 'M4A ') return 'audio/mp4';
    if (brand == 'qt  ') return 'video/quicktime';
    if (brand.startsWith('3gp')) return 'video/3gpp';
    if (type == MessageType.video) return 'video/mp4';
    if (hint == 'audio/mp4') return 'audio/mp4';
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

  static bool get canExportVideo => _nativeVideo;

  static Future<Uint8List?> videoFrame(File file, Duration position) async {
    try {
      if (!_nativeVideo) {
        return await _probe(file, (player) async {
          if (position > Duration.zero) await player.seek(position);
          return player.screenshot();
        });
      }
      return await _exporter
          .invokeMethod<Uint8List>('frame', {
            'source': file.path,
            'positionMicros': math.max(0, position.inMicroseconds),
          })
          .timeout(const Duration(seconds: 10));
    } on Exception {
      return null;
    } on UnsupportedError {
      return null;
    }
  }

  static Future<
    ({int width, int height, int durationMs, int bytes, bool animated})
  >
  reviewInfo(File file, {required bool video}) async {
    final bytes = await file.length();
    if (video) {
      final info = await _inspectVideo(file);
      return (
        width: info.width,
        height: info.height,
        durationMs: info.durationMs,
        bytes: bytes,
        animated: false,
      );
    }
    final size = await _dimensions(file);
    final mime = await _mime(file, file.path, MessageType.image);
    return (
      width: size.width,
      height: size.height,
      durationMs: 0,
      bytes: bytes,
      animated: mime == 'image/gif',
    );
  }

  /// Layout hints only. Delivery still validates and measures the encoded file.
  static Future<Map<String, int>> previewMetadata(
    File source,
    MessageType type,
  ) async {
    try {
      if (type == MessageType.video) {
        final info = await _inspectVideo(source)
            .timeout(const Duration(seconds: 10));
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
    final edit = VideoEdit.read(metadata);
    final prepared = metadata['mediaPrepared'] == true;
    if (edit.changed && (!video || prepared || selected == 'original')) {
      throw const FormatException('invalid_video_edit');
    }
    if (prepared &&
        (video ? mime != 'video/mp4' : !image || mime != 'image/jpeg')) {
      throw const FormatException('invalid_media_preview');
    }
    _check(active);
    File output = source;
    final details = <String, dynamic>{};
    try {
      if (image ||
          type == MessageType.gif ||
          type == MessageType.sticker && mime.startsWith('image/')) {
        if (!prepared && selected != 'original') {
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
        final result = prepared
            ? await _inspectVideo(source)
            : await _video(source, staging, selected, edit, active);
        output = result.file;
        if (!prepared && output.path == source.path) selected = 'original';
        if (output.path != source.path) mime = 'video/mp4';
        details['width'] = result.width;
        details['height'] = result.height;
        details['duration'] = math.max(1, (result.durationMs / 1000).round());
      } else if (type == MessageType.audio) {
        final recorded = nchatDurationOf(message);
        final seconds = recorded > 0 ? recorded : await _audioDuration(source);
        if (seconds != null) details['duration'] = seconds;
      }
      if (type != MessageType.file) {
        final ext = switch (mime) {
          'image/jpeg' => 'jpg',
          'video/mp4' => 'mp4',
          'video/quicktime' => 'mov',
          'video/3gpp' => '3gp',
          'video/x-matroska' => 'mkv',
          'video/webm' => 'webm',
          'audio/mp4' => 'm4a',
          _ => lookupMimeType(name) == mime ? null : extensionFromMime(mime),
        };
        if (ext != null) name = p.setExtension(name, '.$ext');
      }
      final size = await output.length();
      if (size == 0) throw const FormatException('empty_media');
      _check(active);
      metadata
        ..remove('mediaPrepared')
        ..remove('videoStart')
        ..remove('videoEnd')
        ..remove('videoMuted');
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
      final frame = video ? await videoFrame(file, Duration.zero) : null;
      if (video && frame == null) return null;
      // Native frames are bounded, metadata-free JPEGs. Do not re-encode
      // them when the requested thumbnail already fits the maximum edge.
      if (_nativeVideo && frame != null && width >= 512) return frame;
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
