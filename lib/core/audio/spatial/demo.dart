import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

// Original non-musical test signal: repeated filtered-noise sweeps move L–C–R.
// No media assets, network, microphone or shared audio capture are involved.
Future<File> createSpatialDemo() => Isolate.run(() async {
  const rate = 48000, frames = 12 * rate;
  final wave = ByteData(44 + frames * 4);
  void tag(int offset, String name) {
    for (int i = 0; i < name.length; i++) {
      wave.setUint8(offset + i, name.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  wave.setUint32(4, wave.lengthInBytes - 8, Endian.little);
  tag(8, 'WAVEfmt ');
  wave.setUint32(16, 16, Endian.little);
  wave.setUint16(20, 1, Endian.little);
  wave.setUint16(22, 2, Endian.little);
  wave.setUint32(24, rate, Endian.little);
  wave.setUint32(28, rate * 4, Endian.little);
  wave.setUint16(32, 4, Endian.little);
  wave.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  wave.setUint32(40, frames * 4, Endian.little);
  final random = Random(2505);
  double smooth = 0, low = 0;
  for (var i = 0; i < frames; i++) {
    final seconds = i / rate;
    final phase = seconds % 1;
    final pan = (1 - cos(seconds * pi / 2)) * pi / 4;
    smooth += (.08 + .45 * phase) * (random.nextDouble() * 2 - 1 - smooth);
    low += .025 * (smooth - low);
    final envelope = min(1.0, phase * 35) * min(1.0, (1 - phase) * 6);
    final signal = 11500 * (smooth - low) * envelope;
    wave.setInt16(44 + 4 * i, (signal * cos(pan)).round(), Endian.little);
    wave.setInt16(46 + 4 * i, (signal * sin(pan)).round(), Endian.little);
  }
  final dir = await Directory.systemTemp.createTemp('nova-spatial-');
  try {
    return await File('${dir.path}/sweep.wav')
        .writeAsBytes(wave.buffer.asUint8List());
  } catch (_) {
    await dir.delete(recursive: true);
    rethrow;
  }
});
