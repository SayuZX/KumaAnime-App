part of 'preparation.dart';

bool get _nativeVideo =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

typedef _Video = ({
  File file,
  int width,
  int height,
  int durationMs,
  bool audio,
});

_Video _videoInfo(
  File file,
  int? width,
  int? height,
  num? millis, {
  bool audio = true,
}) {
  if (width == null ||
      height == null ||
      width <= 0 ||
      height <= 0 ||
      millis == null ||
      !millis.isFinite ||
      millis <= 0) {
    throw const FormatException('invalid_video');
  }
  return (
    file: file,
    width: width,
    height: height,
    durationMs: math.max(1, millis.round()),
    audio: audio,
  );
}

Future<T> _probe<T>(File file, FutureOr<T> Function(kit.Player) read) async {
  kit.MediaKit.ensureInitialized();
  final player = kit.Player(
    configuration: const kit.PlayerConfiguration(
      muted: true,
      protocolWhitelist: ['file'],
      bufferSize: 2 * 1024 * 1024,
    ),
  );
  final ready = Completer<void>();
  void update(Object? _) {
    final state = player.state;
    if (!ready.isCompleted &&
        (state.width ?? 0) > 0 &&
        (state.height ?? 0) > 0 &&
        state.duration > Duration.zero) {
      ready.complete();
    }
  }

  final subscriptions = [
    player.stream.width.listen(update),
    player.stream.height.listen(update),
    player.stream.duration.listen(update),
  ];
  try {
    await openNChatVideo(
      player,
      kit.Media(file.uri.toString()),
    ).timeout(const Duration(seconds: 10));
    update(null);
    await ready.future.timeout(const Duration(seconds: 10));
    return await read(player);
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    await player.dispose();
  }
}

// Serialize hardware encoders across review previews and concurrent sends.
const _exporter = MethodChannel('nova/nchat/video_export');
Future<void> _encoder = Future.value();

Future<_Video> _inspectVideo(File source) async {
  if (!_nativeVideo) {
    return _probe(source, (player) {
      final state = player.state;
      return _videoInfo(
        source,
        state.width,
        state.height,
        state.duration.inMilliseconds.toDouble(),
      );
    });
  }
  final info = await _exporter
      .invokeMapMethod<String, dynamic>('inspect', {'source': source.path})
      .timeout(const Duration(seconds: 10));
  return _videoInfo(
    source,
    info?['width'] as int?,
    info?['height'] as int?,
    info?['durationMs'] as int?,
    audio: info?['audio'] == true,
  );
}

Future<void> _cancelExport(String output) async {
  try {
    await _exporter.invokeMethod<void>('cancel', output);
  } on Exception {
    // The engine can detach while cancellation crosses the channel.
  }
}

Future<_Video> _video(
  File source,
  Directory staging,
  String quality,
  VideoEdit edit,
  bool Function() active,
) async {
  final original = await _inspectVideo(source);
  if (!_nativeVideo && edit.changed)
    throw const FormatException('unsupported_video_edit');
  if (!_nativeVideo || quality == 'original') return original;
  final expected = edit.durationMs(original.durationMs);
  final previous = _encoder;
  final done = Completer<void>();
  _encoder = done.future;
  await previous;
  try {
    _check(active);
    final destination = await _destination(source, staging, 'video.mp4');
    _check(active);
    final hd = quality == 'hd';
    final scale = math.min(
      (hd ? 1080 : 720) / math.min(original.width, original.height),
      (hd ? 1920 : 1280) / math.max(original.width, original.height),
    );
    final deadline = Stopwatch()..start();
    final timeout = Duration(milliseconds: math.max(90000, expected * 8));
    final cancel = Timer.periodic(const Duration(milliseconds: 250), (timer) {
      if (active() && deadline.elapsed < timeout) return;
      timer.cancel();
      unawaited(_cancelExport(destination.path));
    });
    try {
      final success = await _exporter.invokeMethod<bool>('export', {
        'source': source.path,
        'output': destination.path,
        'quality': quality,
        'muted': edit.muted,
        'audio': original.audio,
        if (edit.start != 0) 'startMs': edit.start * 1000,
        if (edit.end != null) 'endMs': edit.end! * 1000,
        if (scale < 1)
          'height': math.max(2, (original.height * scale).round() & ~1),
      });
      _check(active);
      if (success != true ||
          await destination.length() == 0 ||
          await _mime(destination, 'video.mp4', MessageType.video) !=
              'video/mp4') {
        throw const FormatException('video_encode_failed');
      }
      final result = await _inspectVideo(destination);
      _check(active);
      // Container timestamps can differ from the final video frame. A
      // missing segment or an ignored trim must never fall back to the source.
      if (result.audio != (original.audio && !edit.muted) ||
          (result.durationMs - expected).abs() > 500) {
        throw const FormatException('video_duration_mismatch');
      }
      return result;
    } on Object {
      if (await destination.exists()) await destination.delete();
      rethrow;
    } finally {
      cancel.cancel();
    }
  } finally {
    done.complete();
  }
}
