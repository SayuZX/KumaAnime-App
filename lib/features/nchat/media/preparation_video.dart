part of 'preparation.dart';

bool get _nativeVideo =>
    Platform.isAndroid || Platform.isIOS || Platform.isMacOS;

typedef _Video = ({File file, int width, int height, int seconds});

_Video _videoInfo(File file, int? width, int? height, double? millis) {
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
    seconds: math.max(1, (millis / 1000).round()),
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
  final ready = Completer<bool>();
  void update(Object? _) {
    final state = player.state;
    if (!ready.isCompleted &&
        (state.width ?? 0) > 0 &&
        (state.height ?? 0) > 0 &&
        state.duration > Duration.zero) {
      ready.complete(true);
    }
  }

  final subscriptions = [
    player.stream.width.listen(update),
    player.stream.height.listen(update),
    player.stream.duration.listen(update),
    player.stream.error.listen((_) {
      if (!ready.isCompleted) ready.complete(false);
    }),
  ];
  try {
    await player.open(kit.Media(file.uri.toString()), play: false);
    update(null);
    if (!await ready.future.timeout(const Duration(seconds: 10))) {
      throw const FormatException('invalid_video');
    }
    return await read(player);
  } finally {
    for (final subscription in subscriptions) {
      await subscription.cancel();
    }
    await player.dispose();
  }
}

Future<Uint8List?> _cover(File file) => _nativeVideo
    ? VideoCompress.getByteThumbnail(
        file.path,
        quality: 85,
        position: 0,
      ).timeout(const Duration(seconds: 10))
    : _probe(file, (player) => player.screenshot());

// The platform compressor owns one process-wide encoder and cancel handle.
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
  final MediaInfo info;
  try {
    info = await VideoCompress.getMediaInfo(source.path);
  } on TypeError {
    // Native getMediaInfo returns null or an empty map for an invalid track.
    throw const FormatException('invalid_video');
  }
  return _videoInfo(source, info.width, info.height, info.duration);
}

Future<_Video> _video(
  File source,
  Directory staging,
  String quality,
  bool Function() active,
) async {
  final original = await _inspectVideo(source);
  if (!_nativeVideo || quality == 'original') return original;
  final previous = _encoder;
  final done = Completer<void>();
  _encoder = done.future;
  await previous;
  File? temporary;
  final destination = File(p.join(staging.path, 'video.mp4'));
  var staged = false;
  try {
    _check(active);
    if (p.equals(source.path, destination.path))
      throw const FormatException('invalid_staging');
    await staging.create(recursive: true);
    _check(active);
    var stopping = false;
    final events = VideoCompress.compressProgress$.subscribe((_) {
      if (stopping || active() || !VideoCompress.isCompressing) return;
      stopping = true;
      unawaited(VideoCompress.cancelCompression());
    });
    final MediaInfo? result;
    try {
      result = await VideoCompress.compressVideo(
        source.path,
        includeAudio: true,
        quality: quality == 'hd'
            ? VideoQuality.Res1920x1080Quality
            : VideoQuality.Res1280x720Quality,
      );
    } finally {
      events.unsubscribe();
    }
    final file = result?.file;
    if (file == null || result == null || p.equals(source.path, file.path)) {
      _check(active);
      throw const FormatException('video_encode_failed');
    }
    temporary = file;
    _check(active);
    if (result.isCancel == true)
      throw const NovaMemberException('cancelled', 'media_cancelled');
    final encoded = _videoInfo(
      destination,
      result.width,
      result.height,
      result.duration,
    );
    if (encoded.seconds + 1 < original.seconds || await file.length() == 0) {
      throw const FormatException('video_encode_failed');
    }
    // Native video_compress may use an external app cache on Android. Move
    // the result into private staging even when that crosses filesystems.
    try {
      await file.rename(destination.path);
      temporary = null;
    } on FileSystemException {
      await file.copy(destination.path);
    }
    _check(active);
    staged = true;
    return encoded;
  } finally {
    done.complete();
    if (temporary != null && await temporary.exists()) await temporary.delete();
    if (!staged &&
        !p.equals(source.path, destination.path) &&
        await destination.exists()) {
      await destination.delete();
    }
  }
}
