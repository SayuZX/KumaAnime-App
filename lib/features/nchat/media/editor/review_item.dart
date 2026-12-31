import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/mediaUploadService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../preparation.dart';
import 'video_edit.dart';

// Only paths created by this review can be released. A camera/gallery file
// can have the same name as an editor export, even inside the cache directory.
final _owned = <String, Directory?>{};

Future<void> releaseReviewFile(String path) async {
  if (!_owned.containsKey(path)) return;
  final directory = _owned.remove(path);
  try {
    if (directory == null) {
      await File(path).delete();
    } else {
      await directory.delete(recursive: true);
    }
  } on PathNotFoundException {
    // Cache may already have been reclaimed.
  } on FileSystemException catch (error) {
    Logs.messages.log('Editor cleanup: ${error.osError?.errorCode}');
  }
}

typedef ReviewInfo = ({
  int width,
  int height,
  int durationMs,
  int bytes,
  bool animated,
});

final class ReviewItem {
  ReviewItem(this.source, this.kind);

  final String source;
  final ChatMediaKind kind;
  bool get video => kind == ChatMediaKind.video;
  MessageType get type => video ? MessageType.video : MessageType.image;
  String? _photo;
  String get path => _photo ?? source;
  VideoEdit clip = const VideoEdit();
  bool get edited => _photo != null || clip.changed;
  String? _preview;
  String? _quality;
  int? _bytes;
  String? get preview => _preview;
  bool showingOutput = false;
  bool _transferred = false;
  Future<ReviewInfo>? _info;
  Future<ReviewInfo> get info =>
      _info ??= MediaPreparation.reviewInfo(File(path), video: video);

  int estimate(ReviewInfo info, String quality) {
    if (_bytes != null) return _bytes!;
    if (quality == 'original' || info.animated) return info.bytes;
    final hd = quality == 'hd';
    final pixels = info.width * info.height;
    if (video) {
      final seconds = clip.durationMs(info.durationMs) / 1000;
      final frame = math.min(pixels, hd ? 1920 * 1080 : 1280 * 720);
      final rate = frame * 4 + (clip.muted ? 0 : 128000);
      return math.min(
        (info.bytes * seconds * 1000 / info.durationMs).ceil(),
        (seconds * rate / 8).ceil(),
      );
    }
    final ratio = math.min(
      1.0,
      (hd ? 2560 : 1280) / math.max(info.width, info.height),
    );
    return math.min(
      info.bytes,
      (pixels * ratio * ratio * (hd ? .48 : .27)).ceil(),
    );
  }

  void clearPreview() {
    if (_preview != null) unawaited(releaseReviewFile(_preview!));
    _preview = null;
    _bytes = null;
    _quality = null;
    showingOutput = false;
  }

  void dispose() {
    if (!_transferred) reset();
  }

  void reset() {
    clearPreview();
    if (_photo != null) {
      unawaited(releaseReviewFile(_photo!));
      _photo = null;
      _info = null;
    }
    clip = const VideoEdit();
  }

  void replacePhoto(String file) {
    if (file == path) return;
    reset();
    if (file == source) return;
    _owned[file] = null;
    _photo = file;
  }

  Future<void> preparePreview({
    required String owner,
    required String room,
    required String quality,
    required bool Function() active,
  }) async {
    if (preview != null && _quality == quality) {
      showingOutput = true;
      return;
    }
    clearPreview();
    final temp = await getTemporaryDirectory();
    final staging = await temp.createTemp('nchat-review-');
    var retained = false;
    try {
      final values = <String, dynamic>{
        'mediaQuality': quality,
        ...clip.metadata,
      };
      final file = await MediaPreparation.prepare(
        File(path),
        staging,
        ChatMessage(id: '', senderId: owner, type: type),
        original: false,
        room: room,
        metadata: values,
        active: active,
      );
      if (!active() || file.path == path) return;
      _preview = file.path;
      _bytes = values['fileSize'] as int;
      _quality = values['mediaQuality'] as String;
      showingOutput = true;
      _owned[file.path] = staging;
      retained = true;
    } finally {
      if (!retained && await staging.exists())
        await staging.delete(recursive: true);
    }
  }

  // Transfer ownership of exactly the bytes the user previewed to the room.
  // The room releases them only after the outbox has copied the attachment.
  String take(Map<String, Map<String, dynamic>> edits) {
    final output = _preview ?? path;
    if (_preview != null || edited) {
      edits[output] = {
        if (_preview != null) ...{
          'mediaPrepared': true,
          'mediaQuality': _quality,
        } else
          ...clip.metadata,
        if (output != source)
          'fileName': p.setExtension(p.basename(source), p.extension(output)),
      };
    }
    if (_photo != null && _photo != output)
      unawaited(releaseReviewFile(_photo!));
    _transferred = true;
    return output;
  }
}
