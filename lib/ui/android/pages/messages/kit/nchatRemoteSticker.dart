import 'dart:async';
import 'dart:io' show Platform;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:kumaanime/core/messages/nchatPrefsService.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/core/messages/telegramStickerService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatStickerSlots.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart' as kit;
import 'package:media_kit_video/media_kit_video.dart' as kit_video;
import 'package:video_compress/video_compress.dart';
import 'package:video_player/video_player.dart';
import 'package:visibility_detector/visibility_detector.dart';

part 'remoteStickerFrames.dart';

class NChatRemoteSticker extends StatefulWidget {
  const NChatRemoteSticker({
    super.key,
    required this.reference,
    this.stickerId,
    this.packId,
    this.assetVersion = 1,
    this.thumbnail,
    this.size = 140,
    this.formatHint,
    this.telegram,
    this.animate = true,
  });

  final String reference;
  final String? stickerId, packId, thumbnail;
  final int assetVersion;
  final TelegramStickerService? telegram;
  final double size;
  final bool animate;

  /// Legacy metadata can disagree with the negotiated response. Bytes win.
  final String? formatHint;

  static Future<void> preload(String reference, {
    TelegramStickerService? telegram,
    String? stickerId,
    String? packId,
    int assetVersion = 1,
    bool preview = false,
  }) async {
    await StickerCacheService.instance.fetch(reference, telegram: telegram,
        packId: packId, stickerId: stickerId, assetVersion: assetVersion, preview: preview);
  }

  @override
  State<NChatRemoteSticker> createState() => _NChatRemoteStickerState();
}

class _NChatRemoteStickerState extends State<NChatRemoteSticker> with WidgetsBindingObserver {
  late final _slots = NChatStickerSlots(_refresh);
  final _key = UniqueKey();
  final _settings = NChatSettings.instance;
  late final _motion = Listenable.merge([
    NChatPrefsService.instance,
    for (final key in ['animateStickers', 'disableAnimations', 'motionPercent'])
      _settings.changes(key),
  ]);
  final _cache = StickerCacheService.instance;
  final _progress = ValueNotifier<double?>(null);
  StreamSubscription<List<ConnectivityResult>>? _network;
  Timer? _interaction;
  Offset? _down;
  CachedSticker? _art, _preview;
  int _generation = 0;
  bool _visible = false, _busy = false, _failed = false, _repaired = false;
  bool _previewFailed = false, _foreground = true;
  bool _track = false, _current = false, _reduced = false;
  NChatTier _tier = NChatTier.balanced;

  bool get _active => _foreground && _current && (!_trackMotion || _visible);
  bool get _trackMotion => widget.animate && _track;
  bool get _canMove => widget.animate && !_reduced && !NChatTokens.reduceMotion &&
      _settings.flag('animateStickers');
  bool get _wantsMotion => _canMove && (_tier != NChatTier.lite || _interaction != null);
  bool get _hasPreview => (widget.thumbnail?.isNotEmpty ?? false) && widget.thumbnail != widget.reference;

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance..addObserver(this);
    _foreground = binding.lifecycleState == null || binding.lifecycleState == AppLifecycleState.resumed;
    _motion.addListener(_refresh);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tier = NChatPerformance.watch(context);
    _current = NChatPerformance.active(context) && ModalRoute.isCurrentOf(context) != false;
    _track = Scrollable.maybeOf(context) != null;
    _reduced = MediaQuery.disableAnimationsOf(context);
    if (!_active || !_canMove) _stopInteraction();
  }

  @override
  void didUpdateWidget(covariant NChatRemoteSticker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.animate) _stopInteraction();
    if (oldWidget.reference != widget.reference || oldWidget.thumbnail != widget.thumbnail ||
        oldWidget.stickerId != widget.stickerId || oldWidget.packId != widget.packId ||
        oldWidget.assetVersion != widget.assetVersion || oldWidget.telegram != widget.telegram) {
      _generation++;
      _stopInteraction();
      _stopRetry();
      _art = _preview = null;
      _failed = _repaired = _busy = _previewFailed = false;
      _progress.value = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground = state == AppLifecycleState.resumed;
    if (foreground == _foreground) return;
    _foreground = foreground;
    if (!foreground) _stopInteraction();
    if (foreground && _failed) _failed = _previewFailed = false;
    _refresh();
  }

  @override
  void didHaveMemoryPressure() {
    _cache.clearMemory();
    _StickerLottie.cache.clear();
    _VideoStill.clear();
    if (!_active && (_preview != null || _art != null)) {
      setState(() => _preview = _art = null);
    }
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _visibility(VisibilityInfo info) {
    final visible = !info.visibleBounds.isEmpty;
    if (!mounted || visible == _visible) return;
    _visible = visible;
    if (!visible) _stopInteraction();
    if (visible && _failed) _failed = false;
    _refresh();
  }

  void _stopInteraction() {
    _interaction?.cancel();
    _interaction = null;
    _down = null;
  }

  void _tap() {
    if (!_active) return;
    if (_failed) {
      _repaired = _previewFailed = _failed = false;
    }
    if (_canMove && _tier == NChatTier.lite) {
      _interaction?.cancel();
      _interaction = Timer(const Duration(seconds: 4), () {
        _interaction = null;
        _refresh();
      });
    }
    _refresh();
  }

  void _retryOnNetworkChange() {
    _network ??= Connectivity().onConnectivityChanged.listen((types) {
      if (types.any((t) => t != ConnectivityResult.none) && _active && _failed && !_busy) {
        _failed = _previewFailed = false;
        _refresh();
      }
    }, onError: (Object _) => _stopRetry());
  }

  void _stopRetry() {
    unawaited(_network?.cancel());
    _network = null;
  }

  Future<void> _load(bool preview) async {
    final generation = _generation;
    _busy = true;
    CachedSticker? result;
    try {
      result = await _cache.fetch(
        preview ? widget.thumbnail! : widget.reference,
        preview: preview,
        stickerId: preview && !widget.thumbnail!.startsWith('tg:') ? null : widget.stickerId,
        packId: preview && !widget.thumbnail!.startsWith('tg:') ? null : widget.packId,
        assetVersion: widget.assetVersion,
        telegram: widget.telegram,
        onProgress: (value) {
          if (mounted && generation == _generation) _progress.value = value;
        },
      );
    } on Exception {
      // The catalog or storage can disappear when changing accounts.
      result = null;
    }
    if (!mounted || generation != _generation) return;
    _progress.value = null;
    _busy = false;
    if (preview) {
      _preview = result;
      _previewFailed = result == null;
    } else {
      _art = result;
      _failed = result == null;
      if (result != null && result.format != StickerFormat.webm) _preview = null;
    }
    if (_failed) {
      _retryOnNetworkChange();
    } else if (result != null) {
      _stopRetry();
    }
    _refresh();
  }

  void _broken(CachedSticker item) {
    final generation = _generation;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || generation != _generation || _busy ||
          item != _preview && item != _art) return;
      _busy = true;
      await _cache.invalidate(item);
      if (!mounted || generation != _generation) return;
      _busy = false;
      if (item == _preview) {
        _preview = null;
        _previewFailed = true;
      } else {
        _art = null;
        _failed = _repaired;
        _repaired = true;
      }
      if (_failed) _retryOnNetworkChange();
      _refresh();
    });
  }

  @override
  void dispose() {
    _generation++;
    _slots.release();
    _stopInteraction();
    _stopRetry();
    _motion.removeListener(_refresh);
    _progress.dispose();
    VisibilityDetectorController.instance.forget(_key);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Widget _fallback(BuildContext context) => Center(child: AppIcon(
    AppIcons.stickyNote01, size: widget.size * .45, color: context.appColors.textSub,
  ));

  Widget _pending(BuildContext context) {
    if (_failed) return _fallback(context);
    if (!_active) return const SizedBox.shrink();
    return Center(child: SizedBox.square(
      dimension: 18,
      child: ValueListenableBuilder<double?>(
        valueListenable: _progress,
        builder: (_, value, _) => value == null && (_reduced || NChatTokens.reduceMotion)
            ? AppIcon(AppIcons.stickyNote01, size: 18, color: context.appColors.textSub)
            : CircularProgressIndicator(strokeWidth: 2, value: value, color: NChatTokens.accent),
      ),
    ));
  }

  Widget _frame(BuildContext context, CachedSticker item, bool play, int pixels) {
    Widget failed(BuildContext context, Object error, StackTrace? stack) {
      _broken(item);
      return _fallback(context);
    }
    switch (item.format) {
      case StickerFormat.lottie:
        return LottieBuilder(
          lottie: _StickerLottie(item.bytes),
          width: widget.size, height: widget.size, fit: BoxFit.contain,
          animate: play, repeat: play,
          frameRate: _tier == NChatTier.lite ? const FrameRate(20) : FrameRate.composition,
          addRepaintBoundary: false,
          errorBuilder: failed,
        );
      case StickerFormat.webm:
        return _StickerVideo(
          key: ValueKey(item.digest), item: item, play: play, active: _active,
          pixels: pixels, fallback: _preview == null || item == _preview
              ? _fallback(context) : _frame(context, _preview!, false, pixels),
          onFailure: () => _broken(item),
        );
      default:
        final provider = _StickerRaster(item.bytes,
            (digest: item.digest, extent: pixels, play: play && item.format.animated));
        return Image(image: provider, fit: BoxFit.contain, excludeFromSemantics: true,
            gaplessPlayback: true, errorBuilder: failed, key: ValueKey(item.digest));
    }
  }

  @override
  Widget build(BuildContext context) {
    final wants = _wantsMotion;
    final preview = _hasPreview && !_previewFailed && (!wants || _failed);
    if (_active && !_busy && _art == null &&
        (preview ? _preview == null : !_failed)) {
      unawaited(_load(preview));
    }
    final item = _art ?? _preview;
    final play = _slots.request(_active && wants && _art != null && _art!.format.animated,
        _tier, video: _art?.format == StickerFormat.webm);
    final cap = switch (_tier) {
      NChatTier.lite => 224,
      NChatTier.balanced => 352,
      NChatTier.high => 512,
    };
    final pixels = (widget.size * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, cap);
    Widget content = SizedBox.square(
      dimension: widget.size,
      child: item == null ? _pending(context) : _frame(context, item, play, pixels),
    );
    if (widget.animate && (_failed || _tier == NChatTier.lite && _canMove)) {
      content = Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (event) => _down = event.position,
        onPointerCancel: (_) => _down = null,
        onPointerUp: (event) {
          if (_down != null && (event.position - _down!).distanceSquared < 144) _tap();
          _down = null;
        },
        child: content,
      );
    }
    content = RepaintBoundary(child: content);
    return _trackMotion ? VisibilityDetector(key: _key, onVisibilityChanged: _visibility, child: content) : content;
  }
}
