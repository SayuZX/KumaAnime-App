part of 'nchatRemoteSticker.dart';

typedef _BitmapKey = ({String digest, int extent, bool play});

/// Store only the content digest in Flutter's image cache, not a second LRU
/// of unaccounted encoded bytes. Animated codecs live only while displayed.
class _StickerRaster extends ImageProvider<_BitmapKey> {
  _StickerRaster(this.bytes, this.key);
  final Uint8List bytes;
  final _BitmapKey key;

  @override
  Future<_BitmapKey> obtainKey(ImageConfiguration configuration) => SynchronousFuture(key);

  @override
  ImageStreamCompleter loadImage(_BitmapKey key, ImageDecoderCallback decode) {
    final codec = _decode(decode);
    if (!key.play) return OneFrameImageStreamCompleter(_first(codec));
    final stream = MultiFrameImageStreamCompleter(codec: codec, scale: 1);
    stream.addOnLastListenerRemovedCallback(() {
      PaintingBinding.instance.imageCache.evict(key, includeLive: false);
    });
    return stream;
  }

  Future<ui.Codec> _decode(ImageDecoderCallback decode) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer, getTargetSize: (w, h) {
      if (w <= key.extent && h <= key.extent) return const ui.TargetImageSize();
      return w >= h ? ui.TargetImageSize(width: key.extent) : ui.TargetImageSize(height: key.extent);
    });
  }

  static Future<ImageInfo> _first(Future<ui.Codec> pending) async {
    final codec = await pending;
    try {
      return ImageInfo(image: (await codec.getNextFrame()).image);
    } finally {
      codec.dispose();
    }
  }

  @override
  int get hashCode => key.hashCode;
  @override
  bool operator ==(Object other) => other is _StickerRaster && key == other.key;
}

/// The application-wide Lottie cache defaults to 1,000 compositions. Keep a
/// small separate LRU for chat without changing unrelated pages' cache policy.
class _StickerLottie extends MemoryLottie {
  _StickerLottie(Uint8List data) : super(data, backgroundLoading: data.length > 32 * 1024);
  static final cache = <Uint8List, Future<LottieComposition>>{};

  @override
  Future<LottieComposition> load({BuildContext? context}) {
    final hit = cache.remove(bytes);
    if (hit != null) return cache[bytes] = hit;
    if (cache.length >= 8) cache.remove(cache.keys.first);
    return cache[bytes] = _load(context);
  }

  Future<LottieComposition> _load(BuildContext? context) async {
    try {
      return await super.load(context: context);
    } on Object {
      cache.remove(bytes);
      rethrow;
    } finally {
      Lottie.cache.evict(this);
    }
  }
}

kit.Player _softwarePlayer() {
  kit.MediaKit.ensureInitialized();
  return kit.Player(configuration: const kit.PlayerConfiguration(
    muted: true, bufferSize: 1024 * 1024, protocolWhitelist: ['file'],
  ));
}

Future<Uint8List?> _softwarePoster(CachedSticker item) async {
  final player = _softwarePlayer();
  try {
    final surface = kit_video.VideoController(player);
    WidgetsBinding.instance.ensureVisualUpdate();
    await surface.platform.future.timeout(const Duration(seconds: 5));
    await player.open(kit.Media(item.file!.uri.toString()), play: false);
    await surface.waitUntilFirstFrameRendered.timeout(const Duration(seconds: 5));
    return await player.screenshot(format: 'image/png');
  } finally {
    await player.dispose();
  }
}

/// Serial thumbnail extraction avoids starting an entire grid of native
/// decoders for legacy WEBMs that lack a separate Telegram thumbnail.
class _VideoStill {
  static final _frames = <String, Future<Uint8List?>>{};
  static Future<void> _tail = Future.value();

  static void clear() => _frames.clear();

  static Future<Uint8List?> frame(CachedSticker item) {
    final hit = _frames.remove(item.digest);
    if (hit != null) return _frames[item.digest] = hit;
    while (_frames.length >= 12) {
      _frames.remove(_frames.keys.first);
    }
    final pending = _tail.then((_) async {
      try {
        if (Platform.isAndroid) {
          final frame = await VideoCompress.getByteThumbnail(item.file!.path, quality: 90, position: 0)
              .timeout(const Duration(seconds: 5));
          if (frame != null && frame.isNotEmpty) return frame;
        }
        return await _softwarePoster(item);
      } on Exception {
        return null;
      }
    });
    _tail = pending.then((frame) {
      if (frame == null) _frames.remove(item.digest);
    });
    return _frames[item.digest] = pending;
  }
}

class _StickerVideo extends StatefulWidget {
  const _StickerVideo({super.key, required this.item, required this.play,
    required this.active, required this.pixels, required this.fallback, required this.onFailure});

  final CachedSticker item;
  final bool play, active;
  final int pixels;
  final Widget fallback;
  final VoidCallback onFailure;

  @override
  State<_StickerVideo> createState() => _StickerVideoState();
}

class _StickerVideoState extends State<_StickerVideo> {
  static final _silent = VideoPlayerOptions(
    mixWithOthers: true, preventsDisplaySleepDuringVideoPlayback: false,
  );
  VideoPlayerController? _controller;
  kit_video.VideoController? _software;
  Future<Uint8List?>? _poster;
  Timer? _retire;
  bool _ready = false, _failed = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _StickerVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active || widget.play != oldWidget.play) _sync();
  }

  void _sync() {
    _retire?.cancel();
    if (!widget.active) {
      _release();
      return;
    }
    if (widget.play && !_failed) {
      if (_software != null) return;
      if (!Platform.isAndroid) {
        unawaited(_openSoftware());
        return;
      }
      final current = _controller;
      if (current == null) {
        final next = VideoPlayerController.file(widget.item.file!, videoPlayerOptions: _silent);
        _controller = next;
        unawaited(_start(next));
      } else if (_ready) {
        unawaited(_play(current));
      }
    } else {
      final current = _controller;
      if (current != null && _ready) {
        unawaited(current.pause());
        // Briefly keep the paused frame during preference toggles; an idle
        // sticker must not hold a decoder indefinitely.
        _retire = Timer(const Duration(milliseconds: 800), () {
          _release();
          if (mounted) setState(_sync);
        });
      } else {
        _release();
        _poster ??= _VideoStill.frame(widget.item);
      }
    }
  }

  Future<void> _start(VideoPlayerController video) async {
    try {
      await video.initialize().timeout(const Duration(seconds: 10));
      if (video != _controller) return;
      await video.setVolume(0);
      if (video != _controller) return;
      await video.setLooping(true);
      if (video != _controller) return;
      video.addListener(_error);
      setState(() => _ready = true);
      await _play(video);
    } on Exception {
      if (video == _controller) _failure();
    }
  }

  Future<void> _play(VideoPlayerController video) async {
    try {
      await video.play();
    } on Exception {
      if (video == _controller) _failure();
    }
  }

  void _error() {
    if (_controller?.value.hasError ?? false) _failure();
  }

  void _failure() {
    _release();
    unawaited(_openSoftware());
  }

  Future<void> _openSoftware() async {
    final player = _softwarePlayer();
    final surface = _software = kit_video.VideoController(player,
        configuration: const kit_video.VideoControllerConfiguration(hwdec: 'no'));
    try {
      WidgetsBinding.instance.ensureVisualUpdate();
      await surface.platform.future.timeout(const Duration(seconds: 5));
      if (_software != surface) return;
      await player.setPlaylistMode(kit.PlaylistMode.single);
      if (_software != surface) return;
      await player.open(kit.Media(widget.item.file!.uri.toString()), play: false);
      if (_software != surface) return;
      await player.play();
      await surface.waitUntilFirstFrameRendered.timeout(const Duration(seconds: 6));
      if (_software == surface) setState(() => _ready = true);
    } on Exception {
      if (_software != surface) return;
      _failed = true;
      _release();
      _poster ??= _VideoStill.frame(widget.item);
      setState(() {});
    }
  }

  void _release() {
    final surface = _software;
    if (surface != null) {
      _software = null;
      _ready = false;
      unawaited(surface.player.dispose());
    }
    final video = _controller;
    if (video == null) return;
    _controller = null;
    if (_ready) video.removeListener(_error);
    _ready = false;
    unawaited(video.dispose());
  }

  @override
  void dispose() {
    _retire?.cancel();
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final surface = _software;
    if (surface != null && _ready) {
      return kit_video.Video(controller: surface, fill: const Color(0x00000000),
          fit: BoxFit.contain, controls: null, wakelock: false);
    }
    final video = _controller;
    if (video != null && _ready) {
      return FittedBox(fit: BoxFit.contain, child: SizedBox.fromSize(
          size: video.value.size, child: VideoPlayer(video)));
    }
    if (_poster == null) return widget.fallback;
    return FutureBuilder<Uint8List?>(future: _poster, builder: (context, snapshot) {
      final data = snapshot.data;
      if (data == null) {
        if (snapshot.connectionState == ConnectionState.done && (_failed || !widget.play)) {
          widget.onFailure();
        }
        return widget.fallback;
      }
      return Image(image: ResizeImage(MemoryImage(data), width: widget.pixels,
          height: widget.pixels, policy: ResizeImagePolicy.fit),
          fit: BoxFit.contain, excludeFromSemantics: true,
          errorBuilder: (_, _, _) => widget.fallback);
    });
  }
}
