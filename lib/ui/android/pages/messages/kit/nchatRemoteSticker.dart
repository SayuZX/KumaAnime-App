import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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
    this.animate = true,
  });

  final String reference;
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
  bool _decoderBusy = false;
  bool _holdsDecoder = false;
  VideoPlayerController? _video;
  static final _silent = VideoPlayerOptions(mixWithOthers: true, preventsDisplaySleepDuringVideoPlayback: false);
  Uint8List? _tgsJson;
  final _settings = NChatSettings.instance;
  bool _motionDisabled = false;
  bool get _animate => widget.animate && !_motionDisabled &&
      !NChatTokens.reduceMotion && _settings.flag('animateStickers');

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

  void _releaseDecoder() {
    if (!_holdsDecoder) return;
    _holdsDecoder = false;
    _StickerDecoderBudget.release();
  }

  String get _fileId => widget.reference.startsWith(TelegramStickerService.urlPrefix)
      ? widget.reference.substring(TelegramStickerService.urlPrefix.length)
      : widget.reference;

  @override
  void initState() {
    super.initState();
    _settings.changes('animateStickers').addListener(_preferenceChanged);
    unawaited(
      TelegramStickerService.instance.rememberSticker(widget.reference),
    );
    _resolve();
  }

  @override
  void didUpdateWidget(covariant NChatRemoteSticker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.reference != widget.reference) {
      _video?.dispose();
      // Recycling this tile for another sticker must hand the decoder slot back,
      // otherwise scrolling slowly drains the budget until nothing can play.
      _releaseDecoder();
      _video = null;
      _tgsJson = null;
      _url = null;
      _localPath = null;
      _failed = false;
      _decoderBusy = false;
      _resolve();
    } else if (widget.animate != oldWidget.animate) {
      _updatePlayback();
    }
  }

  @override
  void dispose() {
    _settings.changes('animateStickers').removeListener(_preferenceChanged);
    _video?.dispose();
    _releaseDecoder();
    super.dispose();
  }

  bool get _isDirectUrl =>
      widget.reference.startsWith('http://') ||
      widget.reference.startsWith('https://');

  Future<void> _resolveDirect() async {
    final url = widget.reference;
    final hint = widget.formatHint ?? 'static';
    if (!mounted) return;
    setState(() => _url = url);

    if (hint == 'video') {
      if (!_StickerDecoderBudget.tryAcquire()) {
        if (mounted) setState(() => _decoderBusy = true);
        return;
      }
      _holdsDecoder = true;
      final controller = VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: _silent);
      try {
        await controller.initialize();
        await controller.setVolume(0);
        await controller.setLooping(true);
        if (mounted && _animate) await controller.play();
        if (!mounted) {
          await controller.dispose();
          _releaseDecoder();
          return;
        }
        setState(() => _video = controller);
      } catch (_) {
        await controller.dispose();
        _releaseDecoder();
        if (mounted) setState(() => _decoderBusy = true);
      }
      return;
    }

    if (hint == 'animated') {
      try {
        final response = await http.get(Uri.parse(url));
        if (response.statusCode < 200 || response.statusCode > 299) {
          throw StateError('lottie ${response.statusCode}');
        }
        // The importer already gunzipped TGS into plain Lottie JSON, so these
        // bytes must be handed to Lottie as-is rather than decompressed again.
        if (mounted) setState(() => _tgsJson = response.bodyBytes);
      } catch (_) {
        if (mounted) setState(() => _failed = true);
      }
    }
  }

  Future<void> _resolve() async {
    if (_isDirectUrl) {
      await _resolveDirect();
      return;
    }
    final fileId = _fileId;
    final cachedPath =
        fileId.isEmpty ? null : await StickerCacheService.instance.localPathFor(fileId);
    if (!mounted) return;
    if (cachedPath != null) {
      await _loadLocal(cachedPath);
      return;
    }

    final url = await TelegramStickerService.instance.resolve(widget.reference);
    if (!mounted) return;
    setState(() {
      _url = url;
      _failed = url == null;
    });
    if (url == null) return;
    final normalizedUrl = url.toLowerCase().split('?').first;
    if (normalizedUrl.endsWith('.webm')) {
      final controller = VideoPlayerController.networkUrl(Uri.parse(url), videoPlayerOptions: _silent);
      try {
        await controller.initialize();
        await controller.setVolume(0);
        await controller.setLooping(true);
        if (mounted && _animate) await controller.play();
        if (!mounted) {
          await controller.dispose();
          return;
        }
        setState(() => _video = controller);
      } catch (_) {
        await controller.dispose();
        if (mounted) setState(() => _failed = true);
      }
    } else if (normalizedUrl.endsWith('.tgs')) {
      try {
        final response = await http.get(Uri.parse(url));
        if (response.statusCode < 200 || response.statusCode > 299) {
          throw StateError('tgs ${response.statusCode}');
        }
        final decoded = GZipDecoder().decodeBytes(response.bodyBytes);
        if (mounted) setState(() => _tgsJson = Uint8List.fromList(decoded));
      } catch (_) {
        if (mounted) setState(() => _failed = true);
      }
    }
  }

  Future<void> _loadLocal(String path) async {
    final lower = path.toLowerCase();
    if (lower.endsWith('.webm')) {
      final controller = VideoPlayerController.file(File(path), videoPlayerOptions: _silent);
      try {
        await controller.initialize();
        await controller.setVolume(0);
        await controller.setLooping(true);
        if (mounted && _animate) await controller.play();
        if (!mounted) {
          await controller.dispose();
          return;
        }
        setState(() {
          _localPath = path;
          _video = controller;
        });
      } catch (_) {
        await controller.dispose();
        if (mounted) setState(() => _failed = true);
      }
      return;
    }
    if (lower.endsWith('.tgs')) {
      try {
        final bytes = await File(path).readAsBytes();
        final decoded = GZipDecoder().decodeBytes(bytes);
        if (mounted) {
          setState(() {
            _localPath = path;
            _tgsJson = Uint8List.fromList(decoded);
          });
        }
      } catch (_) {
        if (mounted) setState(() => _failed = true);
      }
      return;
    }
    setState(() => _localPath = path);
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
    if (_decoderBusy) {
      // No decoder was available. Show the still frame rather than an endless
      // spinner: a paused sticker reads better than one that never appears.
      return CachedNetworkImage(
        imageUrl: widget.reference,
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
    final normalizedUrl = url.toLowerCase().split('?').first;
    if (normalizedUrl.endsWith('.webm') || normalizedUrl.endsWith('.tgs')) {
      return SizedBox(
        width: widget.size,
        height: widget.size,
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: NChatTokens.accent,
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
