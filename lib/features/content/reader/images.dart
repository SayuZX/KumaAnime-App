import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show MethodChannel, PlatformException;
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:http/http.dart' as http;

import 'reading.dart';

const readerChannel = MethodChannel('kumaanime.app/reader');

class _PageService extends FileService {
  final http.Client client = http.Client();
  static const _timeout = Duration(seconds: 35);
  static const _bytes = 48 * 1024 * 1024;
  @override
  Future<FileServiceResponse> get(
    String url, {
    Map<String, String>? headers,
  }) async {
    final cancel = Completer<void>();
    final deadline = Timer(_timeout, cancel.complete);
    final request =
        http.AbortableRequest(
            'GET',
            Uri.parse(url),
            abortTrigger: cancel.future,
          )
          ..followRedirects = false
          ..headers[HttpHeaders.userAgentHeader] =
              'NovaContent/1.0 (https://github.com/SayuZX/KumaAnime-App)'
          ..headers.addAll(headers ?? const {});
    try {
      final response = await client.send(request);
      final control =
          response.headers[HttpHeaders.cacheControlHeader]?.toLowerCase() ?? '';
      if (response.statusCode == 304) {
        await response.stream.drain<void>();
        deadline.cancel();
        return HttpGetResponse(response, request.url);
      }
      if (response.statusCode != 200 ||
          control.contains('no-store') ||
          (response.contentLength ?? 0) > _bytes) {
        await response.stream.listen(null).cancel();
        throw const HttpException('image');
      }
      Stream<List<int>> stream() async* {
        var size = 0;
        try {
          await for (final bytes in response.stream) {
            size += bytes.length;
            if (size > _bytes) throw const HttpException('size');
            yield bytes;
          }
        } finally {
          deadline.cancel();
        }
      }

      return HttpGetResponse(
        http.StreamedResponse(
          stream(),
          response.statusCode,
          headers: response.headers,
          contentLength: response.contentLength,
        ),
        request.url,
      );
    } on Exception {
      deadline.cancel();
      rethrow;
    }
  }
}

final _cache = CacheManager(
  Config(
    'novaReaderV1',
    stalePeriod: const Duration(days: 3),
    maxNrOfCacheObjects: 80,
    fileService: _PageService()..concurrentFetches = 3,
  ),
);

/// Limit both the Dart decode and the byte transfer to the engine. Work for
/// views that scrolled out while queued is discarded before opening a file.
class _WorkQueue {
  _WorkQueue(this._available);
  final _waiting = Queue<Completer<void>>();
  int _available;
  Future<T?> run<T>(bool Function() visible, Future<T> Function() read) async {
    if (_available == 0) {
      final next = Completer<void>();
      _waiting.add(next);
      await next.future;
    } else {
      _available--;
    }
    try {
      return visible() ? await read() : null;
    } finally {
      if (_waiting.isEmpty) {
        _available++;
      } else {
        _waiting.removeFirst().complete();
      }
    }
  }
}

final _queue = _WorkQueue(1);
final _opening = _WorkQueue(3);

/// Integer source coordinates. Neighbouring regions share the same edge.
typedef Region = ({int top, int bottom, int left, int right});

extension RegionSize on Region {
  int get width => right - left;
  int get height => bottom - top;
  Region slice(int y, int extent) => (
    left: left,
    right: right,
    top: top + y,
    bottom: math.min(bottom, top + y + extent),
  );
}

Region trimMargins(Uint8List rgba, int width, int height, Region original) {
  var x0 = width, y0 = height, x1 = -1, y1 = -1;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = (y * width + x) * 4;
      if (rgba[i + 3] < 16 ||
          (rgba[i] >= 244 && rgba[i + 1] >= 244 && rgba[i + 2] >= 244))
        continue;
      x0 = math.min(x0, x);
      x1 = math.max(x1, x);
      y0 = math.min(y0, y);
      y1 = math.max(y1, y);
    }
  }
  if (x1 < x0 || y1 < y0) return original;
  int margin(int blank, int sample, int full) =>
      ((blank - 1) * full / sample).floor().clamp(0, full ~/ 6);
  return (
    left: margin(x0, width, original.width),
    right: original.width - margin(width - x1 - 1, width, original.width),
    top: margin(y0, height, original.height),
    bottom: original.height - margin(height - y1 - 1, height, original.height),
  );
}

Future<T> _read<T>(
  String path,
  Future<T> Function(ui.ImageDescriptor) read,
) async {
  final bytes = await ui.ImmutableBuffer.fromFilePath(path);
  try {
    final info = await ui.ImageDescriptor.encoded(bytes);
    try {
      return await read(info);
    } finally {
      info.dispose();
    }
  } finally {
    bytes.dispose();
  }
}

Future<ui.Image> _frame(ui.ImageDescriptor info, int width, int height) async {
  final codec = await info.instantiateCodec(
    targetWidth: width,
    targetHeight: height,
  );
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

class ReaderImage {
  const ReaderImage(this.path, this.original, this.region);
  final String path;
  final Region original, region;
  double get ratio => region.height / region.width;
  static Future<ReaderImage?> open(
    String url, {
    required bool local,
    required bool crop,
    required bool Function() visible,
    bool retry = false,
  }) => _opening.run(visible, () async {
    if (retry && !local) await _cache.removeFile(url);
    final path = local
        ? File.fromUri(Uri.parse(url)).path
        : (await _cache.getSingleFile(url)).path;
    return _read(path, (info) async {
      final bounds = (left: 0, top: 0, right: info.width, bottom: info.height);
      if (bounds.width < 1 ||
          bounds.height < 1 ||
          bounds.width > 65536 ||
          bounds.height > 1000000) {
        throw const FormatException('image');
      }
      if (!crop) return ReaderImage(path, bounds, bounds);
      final preview = await _frame(
        info,
        math.min(128, bounds.width),
        math.min(384, bounds.height),
      );
      try {
        final bytes = await preview.toByteData();
        final trimmed = bytes == null
            ? bounds
            : trimMargins(
                bytes.buffer.asUint8List(
                  bytes.offsetInBytes,
                  bytes.lengthInBytes,
                ),
                preview.width,
                preview.height,
                bounds,
              );
        return ReaderImage(path, bounds, trimmed);
      } finally {
        preview.dispose();
      }
    });
  });

  /// Android's native region codec never decodes the unseen part of a strip.
  /// Other codecs use a bounded first frame and draw clipped strips from it.
  Future<ui.Image?> load(
    Region area,
    int target,
    ReaderBudget budget,
    bool Function() visible,
  ) => _queue.run(visible, () async {
    if (Platform.isAndroid &&
        (area != original ||
            original.width * original.height > budget.pixels * 2)) {
      try {
        final tile = await readerChannel.invokeMapMethod<String, dynamic>(
          'tile',
          {
            'file': path,
            'left': area.left,
            'right': area.right,
            'top': area.top,
            'bottom': area.bottom,
            'width': target,
            'pixels': budget.pixels,
          },
        );
        if (tile != null) {
          final buffer = await ui.ImmutableBuffer.fromUint8List(
            tile['rgba'] as Uint8List,
          );
          try {
            final desc = ui.ImageDescriptor.raw(
              buffer,
              width: tile['width'] as int,
              height: tile['height'] as int,
              rowBytes: tile['stride'] as int,
              pixelFormat: ui.PixelFormat.rgba8888,
            );
            try {
              return await _frame(desc, desc.width, desc.height);
            } finally {
              desc.dispose();
            }
          } finally {
            buffer.dispose();
          }
        }
      } on PlatformException catch (e) {
        if (e.code == 'memory') rethrow;
      }
    }
    return _read(path, (info) async {
      final scale = math.min(
        1.0,
        math.min(
          target / area.width,
          math.min(
            math.sqrt(budget.pixels / (info.width * info.height)),
            4096 / math.max(info.width, info.height),
          ),
        ),
      );
      final frame = await _frame(
        info,
        math.max(1, (info.width * scale).floor()),
        math.max(1, (info.height * scale).floor()),
      );
      if (area == original) return frame;
      try {
        final recorder = ui.PictureRecorder();
        final canvas = ui.Canvas(recorder);
        final sx = frame.width / info.width, sy = frame.height / info.height;
        final w = math.max(1, (area.width * sx).round()),
            h = math.max(1, (area.height * sy).round());
        canvas.drawImageRect(
          frame,
          ui.Rect.fromLTRB(
            area.left * sx,
            area.top * sy,
            area.right * sx,
            area.bottom * sy,
          ),
          ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          ui.Paint(),
        );
        final picture = recorder.endRecording();
        try {
          return await picture.toImage(w, h);
        } finally {
          picture.dispose();
        }
      } finally {
        frame.dispose();
      }
    });
  });
}
