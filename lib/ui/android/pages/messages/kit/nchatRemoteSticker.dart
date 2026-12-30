import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:http/http.dart' as http;
import 'package:lottie/lottie.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:video_player/video_player.dart';

class NChatRemoteSticker extends StatefulWidget {
  const NChatRemoteSticker({
    super.key,
    required this.reference,
    this.size = 140,
    this.formatHint,
    this.telegram,
    this.animate = true,
  });

  final String reference;
  final TelegramStickerService? telegram;
  final double size;

  /// Grid tiles pass false: a picker showing a whole pack should not run every
  /// animation at once.
  final bool animate;

  /// 'static' | 'animated' | 'video' for catalog stickers served from Drive.
  /// Those URLs carry no file extension, so the format cannot be sniffed from
  /// the path the way Telegram's own file links allow.
  final String? formatHint;

  @override
  State<NChatRemoteSticker> createState() => _NChatRemoteStickerState();
}

/// Hardware video decoders are a scarce, device-wide resource: starting one per
/// WEBM sticker makes MediaCodec fail with NO_MEMORY once a dozen or so are
/// live, which shows up as stickers that never load. Only this many play at
/// once; the rest fall back to their still frame.
class _StickerDecoderBudget {
  static const int _max = 4;
  static int _active = 0;

  static bool tryAcquire() {
    if (_active >= _max) return false;
    _active++;
    return true;
  }

  static void release() {
    if (_active > 0) _active--;
  }
}

class _NChatRemoteStickerState extends State<NChatRemoteSticker> {
  String? _url;
  String? _localPath;
  bool _failed = false;
  int _generation = 0;
  VideoPlayerController? _video;
  static final _silent = VideoPlayerOptions(
    mixWithOthers: true,
    preventsDisplaySleepDuringVideoPlayback: false,
  );
  Uint8List? _tgsJson;
  final _settings = NChatSettings.instance;
  bool _motionDisabled = false;
  bool get _animate =>
      widget.animate &&
      !_motionDisabled &&
      !NChatTokens.reduceMotion &&
      _settings.flag('animateStickers');

  void _updatePlayback() {
    final video = _video;
    if (video != null && video.value.isPlaying != _animate) {
      unawaited(_animate ? video.play() : video.pause());
    }
  }

  void _preferenceChanged() {
    _updatePlayback();
    setState(() {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motionDisabled = MediaQuery.disableAnimationsOf(context);
    _updatePlayback();
  }

  @override
  void initState() {
    super.initState();
    _settings.changes('animateStickers').addListener(_preferenceChanged);
    _resolve();
  }

  @override
  void didUpdateWidget(covariant NChatRemoteSticker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reference != widget.reference ||
        oldWidget.formatHint != widget.formatHint ||
        oldWidget.telegram != widget.telegram) {
      _releaseVideo();
      _tgsJson = null;
      _url = null;
      _localPath = null;
      _failed = false;
      _resolve();
    } else if (widget.animate != oldWidget.animate) {
      _updatePlayback();
    }
  }

  void _releaseVideo() {
    final video = _video;
    if (video == null) return;
    _video = null;
    unawaited(video.dispose().whenComplete(_StickerDecoderBudget.release));
  }

  @override
  void dispose() {
    _settings.changes('animateStickers').removeListener(_preferenceChanged);
    _releaseVideo();
    super.dispose();
  }

  Future<void> _resolve() async {
    final generation = ++_generation;
    final reference = widget.reference;
    bool current() => mounted && generation == _generation;
    try {
      final direct =
          reference.startsWith('https://') || reference.startsWith('http://');
      String? path;
      var format = widget.formatHint ?? 'static';
      if (!direct) {
        final id = reference.startsWith(TelegramStickerService.urlPrefix)
            ? reference.substring(TelegramStickerService.urlPrefix.length)
            : reference;
        path = await StickerCacheService.instance.ensureCached(
          id,
          widget.telegram ?? TelegramStickerService.instance,
        );
        if (!current()) return;
        if (path == null) {
          setState(() => _failed = true);
          return;
        }
        format = switch (path.toLowerCase().split('.').last) {
          'webm' => 'video',
          'tgs' => 'animated',
          _ => 'static',
        };
      }
      if (format == 'video') {
        if (!_StickerDecoderBudget.tryAcquire()) {
          setState(() => _failed = true);
          return;
        }
        VideoPlayerController? pending;
        try {
          final video = pending = path == null
              ? VideoPlayerController.networkUrl(
                  Uri.parse(reference),
                  videoPlayerOptions: _silent,
                )
              : VideoPlayerController.file(
                  File(path),
                  videoPlayerOptions: _silent,
                );
          await video.initialize().timeout(const Duration(seconds: 20));
          if (!current()) return;
          await video.setVolume(0);
          await video.setLooping(true);
          if (!current()) return;
          setState(() => _video = video);
          pending = null;
          _updatePlayback();
        } finally {
          if (pending != null || !current() || _video == null) {
            try {
              await pending?.dispose();
            } finally {
              _StickerDecoderBudget.release();
            }
          }
        }
      } else if (format == 'animated') {
        Uint8List bytes;
        if (path == null) {
          final response = await http
              .get(Uri.parse(reference))
              .timeout(const Duration(seconds: 20));
          if (response.statusCode != 200)
            throw const FormatException('lottie_download');
          bytes = response.bodyBytes;
        } else {
          bytes = await File(path).readAsBytes();
        }
        if (!current()) return;
        if (bytes.length >= 2 && bytes[0] == 0x1f && bytes[1] == 0x8b) {
          final output = BytesBuilder(copy: false);
          await for (final chunk in gzip.decoder.bind(Stream.value(bytes))) {
            if (!current()) return;
            if (output.length + chunk.length > 4 * 1024 * 1024)
              throw const FormatException('tgs_size');
            output.add(chunk);
          }
          bytes = output.takeBytes();
        }
        if (current()) setState(() => _tgsJson = bytes);
      } else if (path != null) {
        setState(() => _localPath = path);
      } else {
        setState(() => _url = reference);
      }
    } catch (_) {
      if (current()) setState(() => _failed = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    if (_failed) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: AppIcon(
          AppIcons.stickyNote01,
          size: widget.size * 0.45,
          color: palette.textSub,
        ),
      );
    }
    final video = _video;
    if (video != null && video.value.isInitialized) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: FittedBox(
          fit: BoxFit.contain,
          child: SizedBox(
            width: video.value.size.width,
            height: video.value.size.height,
            child: VideoPlayer(video),
          ),
        ),
      );
    }
    final tgsJson = _tgsJson;
    if (tgsJson != null) {
      return Lottie.memory(
        tgsJson,
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        // Grid tiles render a single frame: dozens of looping Lottie animations
        // on one screen cost more frame time than the picker can afford.
        repeat: _animate,
        animate: _animate,
        errorBuilder: (_, __, ___) => AppIcon(
          AppIcons.stickyNote01,
          size: widget.size * 0.45,
          color: palette.textSub,
        ),
      );
    }
    final localPath = _localPath;
    if (localPath != null) {
      return Image.file(
        File(localPath),
        width: widget.size,
        height: widget.size,
        fit: BoxFit.contain,
        errorBuilder: (_, __, ___) => AppIcon(
          AppIcons.stickyNote01,
          size: widget.size * 0.45,
          color: palette.textSub,
        ),
      );
    }
    final url = _url;
    if (url == null) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: NChatTokens.accent,
            ),
          ),
        ),
      );
    }
    return CachedNetworkImage(
      imageUrl: url,
      width: widget.size,
      height: widget.size,
      fit: BoxFit.contain,
      errorWidget: (_, __, ___) => AppIcon(
        AppIcons.stickyNote01,
        size: widget.size * 0.45,
        color: palette.textSub,
      ),
    );
  }
}
