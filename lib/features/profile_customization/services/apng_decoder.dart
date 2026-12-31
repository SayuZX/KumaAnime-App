import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter/foundation.dart' show compute;

/// Indexes PNG chunks once, then decodes only the requested APNG patch. The
/// caller must not modify the encoded bytes while the decoder is in use.
class ApngDecoder {
  ApngDecoder._(Uint8List bytes, _Animation animation)
    : _bytes = bytes,
      _animation = animation,
      frameCount = animation.frames.length,
      playCount = animation.plays;

  final int frameCount;

  /// Total plays, not repetitions. Zero means infinite; a still PNG plays once.
  final int playCount;

  Uint8List? _bytes, _scratch;
  _Animation? _animation;
  int _index = 0;
  bool _busy = false;
  ui.Image? _base;
  ui.Rect? _clear;

  static Future<ApngDecoder> open(
    Uint8List bytes, {
    required int maxDimension,
  }) async {
    if (maxDimension < 1) throw RangeError.value(maxDimension, 'maxDimension');
    if (bytes.length > 64 << 20) throw const FormatException('Oversized PNG');
    final input = (bytes: bytes, limit: maxDimension);
    // CRC validation is linear in the encoded size. Only the index (not a
    // second copy of the asset) crosses back from the worker.
    final animation = bytes.length < 256 << 10
        ? _parse(input)
        : await compute(_parse, input, debugLabel: 'APNG index');
    return ApngDecoder._(bytes, animation);
  }

  /// Returns a caller-owned image and the original delay. Always wraps after
  /// the last frame, leaving the play limit to the playback clock.
  Future<({ui.Image image, Duration duration})> nextFrame() async {
    _checkOpen();
    if (_busy) throw StateError('APNG frame already in flight');
    _busy = true;
    final animation = _animation!;
    final frame = animation.frames[_index];
    ui.Image? patch, result;
    try {
      patch = await _decodePatch(frame);
      _checkOpen();
      final full = frame.rect == animation.bounds;
      if (full && (!frame.over || _base == null)) {
        result = patch;
        patch = null;
      } else {
        result = await _compose(animation, frame, patch);
        _checkOpen();
      }

      _index = (_index + 1) % frameCount;
      // PREVIOUS keeps the pre-frame base and its pending clear unchanged.
      // A loop always starts on transparent black, never on the PNG poster.
      if (_index == 0 ||
          (frame.disposal == _Disposal.background && (full || _base == null))) {
        _resetBase();
      } else if (frame.disposal != _Disposal.previous) {
        _resetBase();
        _base = result.clone();
        if (frame.disposal == _Disposal.background) _clear = frame.rect;
      }
      final output = (image: result, duration: frame.duration);
      result = null;
      return output;
    } finally {
      patch?.dispose();
      result?.dispose();
      _busy = false;
    }
  }

  Future<ui.Image> _decodePatch(_Frame frame) async {
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    ui.Codec? codec;
    try {
      buffer = await ui.ImmutableBuffer.fromUint8List(_png(frame));
      _checkOpen();
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      _checkOpen();
      codec = await descriptor.instantiateCodec(
        targetWidth: frame.rect.width.toInt(),
        targetHeight: frame.rect.height.toInt(),
      );
      _checkOpen();
      return (await codec.getNextFrame()).image;
    } on Exception catch (error) {
      throw FormatException('Invalid APNG frame $_index: $error');
    } finally {
      codec?.dispose();
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  // Replace IHDR dimensions and concatenate just this frame's compressed
  // payloads as IDAT. Never inflate, re-encode, or cache all frames in Dart.
  Uint8List _png(_Frame frame) {
    final animation = _animation!;
    final bytes = _bytes!;
    final prefix = animation.prefix;
    final start = prefix.length + 8;
    final end = start + frame.length;
    final scratch = _scratch ??= Uint8List(start + animation.maxPayload + 16);
    final png = Uint8List.sublistView(scratch, 0, end + 16);
    final data = ByteData.sublistView(png);
    png.setRange(0, prefix.length, prefix);
    data.setUint32(16, frame.width);
    data.setUint32(20, frame.height);
    data.setUint32(29, getCrc32(Uint8List.sublistView(png, 12, 29)));
    data.setUint32(prefix.length, frame.length);
    data.setUint32(prefix.length + 4, _idat);
    var offset = start;
    for (final part in frame.parts) {
      png.setRange(offset, offset + part.length, bytes, part.start);
      offset += part.length;
    }
    data.setUint32(end, frame.crc);
    png.setRange(end + 4, end + 16, bytes, bytes.length - 12); // IEND
    return png;
  }

  static final _source = ui.Paint()..blendMode = ui.BlendMode.src;
  static final _over = ui.Paint();
  static final _erase = ui.Paint()..blendMode = ui.BlendMode.clear;

  Future<ui.Image> _compose(
    _Animation animation,
    _Frame frame,
    ui.Image patch,
  ) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final base = _base;
    if (base != null) canvas.drawImage(base, ui.Offset.zero, _source);
    final clear = _clear;
    if (clear != null) canvas.drawRect(clear, _erase);
    canvas.drawImage(patch, frame.rect.topLeft, frame.over ? _over : _source);
    final picture = recorder.endRecording();
    try {
      return await picture.toImage(animation.width, animation.height);
    } finally {
      picture.dispose();
    }
  }

  void _checkOpen() {
    if (_animation == null) throw StateError('APNG decoder disposed');
  }

  void _resetBase() {
    _base?.dispose();
    _base = null;
    _clear = null;
  }

  void rewind() {
    _checkOpen();
    if (_busy) throw StateError('APNG frame still in flight');
    _resetBase();
    _index = 0;
  }

  /// An outstanding [nextFrame] releases its native handles and fails with a
  /// [StateError] as soon as the current native operation returns.
  void dispose() {
    _resetBase();
    _animation = null;
    _bytes = _scratch = null;
  }
}

const _idat = 0x49444154;
final _idatCrc = getCrc32('IDAT'.codeUnits);

enum _Disposal { none, background, previous }

class _Frame {
  _Frame(this.width, this.height, this.rect, this.duration, this.disposal, this.over);

  final int width, height;
  final ui.Rect rect;
  final Duration duration;
  final _Disposal disposal;
  final bool over;
  final parts = <({int start, int length})>[];
  int length = 0;
  int crc = _idatCrc;

  void append(Uint8List bytes, int start, int end, {int? idatCrc}) {
    if (end == start) return;
    final payload = Uint8List.sublistView(bytes, start, end);
    if (length + payload.length > 16 << 20) _invalid('oversized frame');
    crc = length == 0 && idatCrc != null ? idatCrc : getCrc32(payload, crc);
    parts.add((start: start, length: payload.length));
    length += payload.length;
  }
}

class _Animation {
  _Animation(this.width, this.height);

  final int width, height;
  late final bounds = ui.Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
  late final Uint8List prefix;
  final frames = <_Frame>[];
  int plays = 1;
  int maxPayload = 0;
}

Never _invalid(String reason) => throw FormatException('Invalid APNG: $reason');

final _chunkName = RegExp(r'^[A-Za-z]{2}[A-Z][A-Za-z]$');

_Animation _parse(({Uint8List bytes, int limit}) input) {
  final bytes = input.bytes;
  final data = ByteData.sublistView(bytes);
  if (bytes.length < 45 ||
      data.getUint32(0) != 0x89504e47 ||
      data.getUint32(4) != 0x0d0a1a0a ||
      data.getUint32(8) != 13 ||
      data.getUint32(12) != 0x49484452 ||
      getCrc32(Uint8List.sublistView(bytes, 12, 29)) != data.getUint32(29)) {
    _invalid('PNG signature or IHDR');
  }
  final width = data.getUint32(16), height = data.getUint32(20);
  final depth = bytes[24], color = bytes[25];
  final validDepth = switch (color) {
    0 => const {1, 2, 4, 8, 16}.contains(depth),
    3 => const {1, 2, 4, 8}.contains(depth),
    2 || 4 || 6 => depth == 8 || depth == 16,
    _ => false,
  };
  // The native PNG codec may allocate the original raster before scaling.
  if (width == 0 || height == 0 || width > 4096 || height > 4096 ||
      width * height > 8 << 20 || !validDepth ||
      bytes[26] != 0 || bytes[27] != 0 || bytes[28] > 1) {
    _invalid('unsupported canvas');
  }
  final scale = math.min(1.0, input.limit / math.max(width, height));
  final animation = _Animation(
    math.max(1, (width * scale).round()),
    math.max(1, (height * scale).round()),
  );
  final prefix = BytesBuilder(copy: false)..add(Uint8List.sublistView(bytes, 0, 33));
  final frames = animation.frames;
  final metadata = <String>{};
  int? count;
  int sequence = 0, chunks = 0, entries = 0, defaultBytes = 0;
  bool seenIdat = false, lastIdat = false, expectsFdat = false;

  void finishFrame() {
    if (frames.isEmpty) return;
    final length = frames.last.length;
    if (length < 8) _invalid('missing frame data');
    animation.maxPayload = math.max(animation.maxPayload, length);
  }

  for (var offset = 33; offset + 12 <= bytes.length;) {
    final length = data.getUint32(offset);
    final start = offset + 8, end = start + length;
    if (++chunks > 65536 || end + 4 > bytes.length) _invalid('chunk bounds');
    final type = String.fromCharCodes(bytes, offset + 4, start);
    final crc = data.getUint32(end);
    if (!_chunkName.hasMatch(type) ||
        getCrc32(Uint8List.sublistView(bytes, offset + 4, end)) != crc) {
      _invalid('chunk type or CRC');
    }
    switch (type) {
      case 'acTL':
        if (length != 8 || count != null || seenIdat) _invalid('acTL');
        count = data.getUint32(start);
        animation.plays = data.getUint32(start + 4);
        if (count < 1 || count > 4096 || animation.plays > 0x7fffffff) {
          _invalid('animation limits');
        }
      case 'fcTL':
        if (length != 26 || count == null || frames.length >= count ||
            data.getUint32(start) != sequence++) {
          _invalid('fcTL');
        }
        finishFrame();
        final w = data.getUint32(start + 4), h = data.getUint32(start + 8);
        final x = data.getUint32(start + 12), y = data.getUint32(start + 16);
        final num = data.getUint16(start + 20), den = data.getUint16(start + 22);
        final dispose = bytes[start + 24], blend = bytes[start + 25];
        if (w == 0 || h == 0 || x + w > width || y + h > height ||
            (!seenIdat && (w != width || h != height)) ||
            dispose > 2 || blend > 1) {
          _invalid('frame bounds or operation');
        }
        // Snap shared edges, not independent widths, to avoid seams and keep
        // even a one-pixel source patch inside the scaled canvas.
        int sx(int pos) => (pos * animation.width / width).round();
        int sy(int pos) => (pos * animation.height / height).round();
        final left = math.min(sx(x), animation.width - 1);
        final top = math.min(sy(y), animation.height - 1);
        final rect = ui.Rect.fromLTRB(
          left.toDouble(),
          top.toDouble(),
          math.max(left + 1, sx(x + w)).toDouble(),
          math.max(top + 1, sy(y + h)).toDouble(),
        );
        final divisor = den == 0 ? 100 : den;
        final micros = (num * Duration.microsecondsPerSecond + divisor ~/ 2) ~/ divisor;
        frames.add(_Frame(w, h, rect, Duration(microseconds: micros),
            _Disposal.values[dispose], blend == 1));
        expectsFdat = seenIdat;
      case 'IDAT':
        if ((seenIdat && !lastIdat) || (color == 3 && entries == 0)) {
          _invalid('IDAT order or palette');
        }
        if (!seenIdat && count == null) {
          frames.add(_Frame(width, height, animation.bounds, Duration.zero,
              _Disposal.none, false));
        }
        seenIdat = true;
        defaultBytes += length;
        // Without pre-IDAT fcTL the default image is only a poster.
        if (frames.isNotEmpty) frames.last.append(bytes, start, end, idatCrc: crc);
      case 'fdAT':
        if (!expectsFdat || length < 4 || data.getUint32(start) != sequence++) {
          _invalid('fdAT');
        }
        frames.last.append(bytes, start + 4, end);
      case 'IEND':
        if (length != 0 || end + 4 != bytes.length || defaultBytes < 8 ||
            frames.length != (count ?? 1)) {
          _invalid('incomplete image');
        }
        finishFrame();
        animation.prefix = prefix.toBytes();
        return animation;
      case 'PLTE' || 'tRNS' || 'sRGB' || 'gAMA' || 'cHRM' || 'sBIT' || 'cICP' || 'iCCP':
        if (seenIdat || !metadata.add(type) || prefix.length + length > 512 << 10) {
          _invalid('color data');
        }
        if (type == 'PLTE') {
          entries = length ~/ 3;
          if (entries == 0 || entries > 256 || length % 3 != 0 ||
              color == 0 || color == 4 || metadata.contains('tRNS') ||
              (color == 3 && entries > 1 << depth)) {
            _invalid('palette');
          }
        } else if (type == 'tRNS') {
          // Some RGBA encoders retain a suggested PLTE with an obsolete
          // transparency table. Its entries never override per-pixel alpha.
          if (color == 6 && length > 0 && length <= entries) break;
          final valid = switch (color) {
            0 => length == 2,
            2 => length == 6,
            3 => length > 0 && length <= entries,
            _ => false,
          };
          if (!valid) _invalid('transparency');
        }
        prefix.add(Uint8List.sublistView(bytes, offset, end + 4));
      default:
        if (bytes[offset + 4] & 0x20 == 0) _invalid('unknown critical chunk');
    }
    lastIdat = type == 'IDAT';
    offset = end + 4;
  }
  _invalid('missing IEND');
}
