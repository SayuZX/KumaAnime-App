import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart' show getCrc32;
import 'package:flutter_test/flutter_test.dart';
import 'package:kumaanime/features/profile_customization/services/apng_decoder.dart';

const _red = 0xff0000ff;
const _green = 0x00ff00ff;
const _blue = 0x0000ffff;
const _halfBlue = 0x0000ff80;
const _white = 0xffffffff;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('OVER, SOURCE, PREVIOUS and partial BACKGROUND preserve the other pixels', () async {
    final bytes = _png([
      _Patch([_red, _green, _blue, _white], w: 2, h: 2, den: 60),
      _Patch([_halfBlue], x: 1, over: true, disposal: 2, num: 3, den: 0),
      _Patch([0], y: 1, num: 0),
      _Patch([_halfBlue], disposal: 1),
      _Patch([_green], disposal: 2),
      _Patch([_blue], x: 1, y: 1),
    ], plays: 2, splitData: true);
    final decoder = await ApngDecoder.open(bytes, maxDimension: 100);
    addTearDown(decoder.dispose);
    expect((decoder.frameCount, decoder.playCount), (6, 2));
    final first = await decoder.nextFrame();
    addTearDown(first.image.dispose);
    expect(first.duration.inMicroseconds, 16667);
    expect((first.image.width, first.image.height), (2, 2));
    await _expectFrame(decoder, [_red, 0x007f80ff, _blue, _white], micros: 30000);
    await _expectFrame(decoder, [_red, _green, 0, _white], micros: 0);
    await _expectFrame(decoder, [0x00008080, _green, 0, _white]);
    await _expectFrame(decoder, [_green, _green, 0, _white]);
    await _expectFrame(decoder, [0, _green, 0, _blue]);
    await _expectFrame(decoder, [_red, _green, _blue, _white], micros: 16667);
    decoder.dispose();
    expect(await _pixels(first.image), [_red, _green, _blue, _white]);
  });

  test('excludes poster, treats initial PREVIOUS as clear, resets after each play', () async {
    final decoder = await ApngDecoder.open(_png([
      _Patch([_halfBlue], x: 1, y: 1, over: true, disposal: 2),
      _Patch([_red]),
    ], poster: true, plays: 1), maxDimension: 2);
    addTearDown(decoder.dispose);
    expect((decoder.frameCount, decoder.playCount), (2, 1));
    for (var i = 0; i < 2; i++) {
      await _expectFrame(decoder, [0, 0, 0, 0x00008080]);
      await _expectFrame(decoder, [_red, 0, 0, 0]);
    }
  });

  test('original indexed APNG preserves palette, tRNS, delta offsets and timing', () async {
    final bytes = await File('test/fixtures/nova_avatar_v2/original/bats.png').readAsBytes();
    final decoder = await ApngDecoder.open(bytes, maxDimension: 288);
    addTearDown(decoder.dispose);
    expect((decoder.frameCount, decoder.playCount), (33, 0));
    final first = await decoder.nextFrame();
    addTearDown(first.image.dispose);
    final pixels = await _pixels(first.image);
    expect(first.duration.inMicroseconds, 83333);
    expect(pixels[0], 0);
    expect(pixels[96 * 288 + 227], 0xfffeffff);
    expect(pixels[149 * 288 + 5] & 0xff, 51);
    final second = await decoder.nextFrame();
    addTearDown(second.image.dispose);
    expect(second.duration.inMicroseconds, 41667);
    expect((await _pixels(second.image))[94 * 288 + 231], 0xe0d5f4ff);
  });

  test('scales non-square canvas and retains a patch on the bottom-right edge', () async {
    final bytes = _png([_Patch([_red], x: 5, y: 3)], width: 6, height: 4, poster: true);
    final decoder = await ApngDecoder.open(bytes, maxDimension: 3);
    addTearDown(decoder.dispose);
    final frame = await decoder.nextFrame();
    addTearDown(frame.image.dispose);
    expect((frame.image.width, frame.image.height), (3, 2));
    expect(await _pixels(frame.image), [0, 0, 0, 0, 0, _red]);
  });

  test('a plain PNG layer is one still and a subview respects byte offsets', () async {
    final bytes = _png([], splitData: true);
    final padded = Uint8List(bytes.length + 10)..setRange(3, bytes.length + 3, bytes);
    final decoder = await ApngDecoder.open(
      Uint8List.sublistView(padded, 3, bytes.length + 3),
      maxDimension: 2,
    );
    addTearDown(decoder.dispose);
    expect((decoder.frameCount, decoder.playCount), (1, 1));
    await _expectFrame(decoder, [_green, _green, _green, _green], micros: 0);
  });

  test('RGBA alpha takes precedence over the encoder’s suggested palette', () async {
    final decoder = await ApngDecoder.open(_png([
      _Patch([_halfBlue, _red, 0, _green], w: 2, h: 2),
      _Patch([_white]),
    ], suggestedPalette: true), maxDimension: 2);
    addTearDown(decoder.dispose);
    await _expectFrame(decoder, [0x00008080, _red, 0, _green]);
    await _expectFrame(decoder, [_white, _red, 0, _green]);
  });

  test('metadata restart discards pending composition before a partial frame', () async {
    final decoder = await ApngDecoder.open(_png([
      _Patch([_red]), _Patch([_green], x: 1), _Patch([_white], y: 1),
    ], poster: true), maxDimension: 2);
    addTearDown(decoder.dispose);
    await _expectFrame(decoder, [_red, 0, 0, 0]);
    await _expectFrame(decoder, [_red, _green, 0, 0]);
    decoder.rewind();
    await _expectFrame(decoder, [_red, 0, 0, 0]);
  });

  test('cancelled and concurrent calls do not return or advance a frame', () async {
    final decoder = await ApngDecoder.open(_png([]), maxDimension: 2);
    final pending = expectLater(decoder.nextFrame(), throwsStateError);
    final concurrent = expectLater(decoder.nextFrame(), throwsStateError);
    decoder.dispose();
    await Future.wait([pending, concurrent]);
    await expectLater(decoder.nextFrame(), throwsStateError);
  });

  test('rejects corrupt checksums, bounds, counts, sequence and controls', () async {
    final valid = _png([_Patch([_blue])], poster: true);
    final badCrc = Uint8List.fromList(valid)..[30] ^= 1;
    for (final bytes in [
      Uint8List(0),
      badCrc,
      Uint8List.sublistView(valid, 0, valid.length - 1),
      _png([], width: 4097),
      _png([_Patch([_red])]),
      _png([_Patch([_red], x: 2)], poster: true),
      _png([_Patch([_red], disposal: 3)], poster: true),
      _png([_Patch([_red])], poster: true, count: 2),
      _png([_Patch([_red])], poster: true, sequence: 2),
    ]) {
      await expectLater(ApngDecoder.open(bytes, maxDimension: 32), throwsFormatException);
    }
    await expectLater(ApngDecoder.open(valid, maxDimension: 0), throwsRangeError);
  });

  test('does not inflate a later invalid frame while opening or showing frame one', () async {
    final decoder = await ApngDecoder.open(_png([
      _Patch([_red, _green, _blue, _white], w: 2, h: 2),
      _Patch([_red], broken: true),
    ]), maxDimension: 2);
    addTearDown(decoder.dispose);
    await _expectFrame(decoder, [_red, _green, _blue, _white]);
    await expectLater(decoder.nextFrame(), throwsFormatException);
  });
}

Future<List<int>> _pixels(ui.Image image) async {
  final bytes = (await image.toByteData())!;
  return [for (var i = 0; i < bytes.lengthInBytes; i += 4) bytes.getUint32(i)];
}

Future<void> _expectFrame(ApngDecoder decoder, List<int> expected, {int micros = 100000}) async {
  final frame = await decoder.nextFrame();
  try {
    expect(frame.duration.inMicroseconds, micros);
    expect(await _pixels(frame.image), expected);
  } finally {
    frame.image.dispose();
  }
}

class _Patch {
  _Patch(this.pixels, {this.x = 0, this.y = 0, this.w = 1, this.h = 1,
      this.num = 1, this.den = 10, this.disposal = 0, this.over = false, this.broken = false});
  final List<int> pixels;
  final int x, y, w, h, num, den, disposal;
  final bool over, broken;
}

Uint8List _u32(int n) => (ByteData(4)..setUint32(0, n)).buffer.asUint8List();

Uint8List _png(List<_Patch> patches, {int width = 2, int height = 2,
    bool poster = false, int plays = 0, bool splitData = false, int? count,
    int sequence = 0, bool suggestedPalette = false}) {
  final bytes = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String name, List<int> payload) {
    final content = [...name.codeUnits, ...payload];
    bytes..add(_u32(payload.length))..add(content)..add(_u32(getCrc32(content)));
  }

  void image(_Patch p, {required bool idat}) {
    final compressed = p.broken ? List.filled(16, 0) : zlib.encode([
      for (var y = 0; y < p.h; y++) ...[
        0,
        for (var x = 0; x < p.w; x++) ..._u32(p.pixels[y * p.w + x]),
      ],
    ]);
    void emit(List<int> fragment) {
      if (idat) {
        chunk('IDAT', fragment);
      } else {
        chunk('fdAT', [..._u32(sequence++), ...fragment]);
      }
    }
    if (splitData) emit(compressed.sublist(0, 3));
    emit(compressed.sublist(splitData ? 3 : 0));
  }

  chunk('IHDR', [..._u32(width), ..._u32(height), 8, 6, 0, 0, 0]);
  if (patches.isNotEmpty) chunk('acTL', [..._u32(count ?? patches.length), ..._u32(plays)]);
  if (suggestedPalette) {
    chunk('PLTE', [0, 0, 255]);
    chunk('tRNS', [0]);
  }
  if (poster || patches.isEmpty) {
    image(_Patch(List.filled(width * height, _green), w: width, h: height), idat: true);
  }
  for (final (i, p) in patches.indexed) {
    chunk('fcTL', [
      ..._u32(sequence++), ..._u32(p.w), ..._u32(p.h), ..._u32(p.x), ..._u32(p.y),
      p.num >> 8, p.num & 255, p.den >> 8, p.den & 255, p.disposal, p.over ? 1 : 0,
    ]);
    image(p, idat: !poster && i == 0);
  }
  chunk('IEND', []);
  return bytes.takeBytes();
}
