import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/ui/spacing/nova_spacing.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/profile_customization/animations/entrance.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../models/cosmetic_item.dart';
import '../services/cosmetic_cdn_service.dart';
import 'cosmetic_frame.dart';

/// Paints inside the bounds supplied by the avatar, plate or profile viewport.
/// A new [playId] requests an entrance; visibility changes never replay one.
class CosmeticArt extends StatefulWidget {
  const CosmeticArt({
    super.key,
    required this.item,
    this.animate = false,
    this.showStill = true,
    this.playId,
    this.duration = ProfileEffectSettings.maxDuration,
    this.thumbnail = false,
    this.maskNameplate = false,
    this.parallax,
    this.loadingIndicator,
    this.onFinished,
    this.claimEntrance,
  });

  // Both the 384×72 still and the 352×66 animation share this canvas.
  static const nameplateAspect = 16 / 3;

  final CosmeticItem item;
  final bool animate, showStill, thumbnail, maskNameplate;
  final Object? playId;
  final Duration duration;
  final ValueGetter<Offset>? parallax;
  final Widget? loadingIndicator;
  final VoidCallback? onFinished;
  final bool Function()? claimEntrance;

  @override
  State<CosmeticArt> createState() => _CosmeticArtState();
}

class _CosmeticArtState extends State<CosmeticArt>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  AnimationController? _clock;
  late final _fade = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 4),
    TweenSequenceItem(tween: ConstantTween(1.0), weight: 77),
    TweenSequenceItem(
      tween: Tween(
        begin: 1.0,
        end: 0.0,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 19,
    ),
  ]).animate(_clock!);
  late final _stillOpacity = ReverseAnimation(_fade);
  Key? _visibilityKey;
  bool _inView = false, _played = false, _decoding = false;
  ui.Codec? _codec;
  ValueNotifier<ui.Image>? _frame;
  Object? _request;
  int _index = 0;
  Duration _next = Duration.zero;
  Duration _duration = Duration.zero;
  VoidCallback? _ticket;
  NChatTier _tier = NChatTier.high;
  double _pixelRatio = 1;
  ValueNotifier<Offset>? _tilt;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CosmeticArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item.id != widget.item.id ||
        oldWidget.playId != widget.playId) {
      _stop();
      _played = false;
    } else if (oldWidget.item.motion.sha256 != widget.item.motion.sha256) {
      _cancelEntrance();
    }
    _sync();
  }

  void _cancelEntrance() {
    final notify = _request != null && widget.onFinished != null;
    _stop();
    if (!notify) return;
    final play = widget.playId;
    final id = widget.item.id;
    scheduleMicrotask(() {
      if (mounted && widget.playId == play && widget.item.id == id) {
        widget.onFinished?.call();
      }
    });
  }

  void _sync() {
    // Scroll cache rows must not fetch even a still until first painted.
    if ((widget.item.slot == DecorationSlot.nameplate || widget.item.original) &&
        Scrollable.maybeOf(context) != null) {
      _visibilityKey ??= UniqueKey();
      if (!_inView) return;
    }
    if (!widget.animate || widget.thumbnail) {
      _stop();
      return;
    }
    final tier = NChatPerformance.effectsTier(context);
    final life = WidgetsBinding.instance.lifecycleState;
    if (widget.duration <= Duration.zero ||
        tier == NChatTier.lite ||
        (_request != null && tier.index < _tier.index) ||
        (life != null && life != AppLifecycleState.resumed) ||
        !NChatPerformance.active(context) ||
        ModalRoute.isCurrentOf(context) == false ||
        AppAnimations.disabled(context)) {
      _played = true;
      _cancelEntrance();
      return;
    }
    if (_played) return;
    // The avatar wrapper also gates its local Wraith renderer and interactions.
    if (widget.item.slot == DecorationSlot.effect &&
        Scrollable.maybeOf(context) != null && !_inView) {
      _visibilityKey ??= UniqueKey();
      return;
    }
    _played = true;
    if (widget.claimEntrance?.call() == false) {
      _stop();
      return;
    }
    WidgetsBinding.instance.addObserver(this);
    final request = _request = Object();
    _tier = tier;
    _pixelRatio = MediaQuery.devicePixelRatioOf(context);
    _ticket = () => unawaited(_load(request));
    if (!CosmeticBudget.request(
      _ticket!,
      _finish,
      limit: tier == NChatTier.high ? 3 : 2,
    )) {
      _ticket = null;
      _cancelEntrance();
    }
  }

  void _visibilityChanged(VisibilityInfo info) {
    if (!mounted || info.key != _visibilityKey) return;
    final visible = !info.visibleBounds.isEmpty;
    if (visible == _inView) return;
    _inView = visible;
    // Stopping forgets this detector; defer until the package finishes
    // iterating the current batch of visibility callbacks.
    scheduleMicrotask(() {
      if (!mounted || info.key != _visibilityKey) return;
      if (_inView) {
        _sync();
        if (widget.item.slot == DecorationSlot.nameplate || widget.item.original ||
            _visibilityKey == null || widget.loadingIndicator != null) {
          setState(() {});
        }
      } else if (_request != null) {
        _finish();
      } else if (widget.item.slot == DecorationSlot.nameplate || widget.item.original) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _finish();
  }

  Future<void> _load(Object request) async {
    final ui.Codec codec;
    try {
      final data = await NovaCosmeticCdnService.instance.load(
        widget.item.motion,
      );
      if (request != _request) return;
      _duration = entranceDuration(
        data,
        widget.duration,
        effect: widget.item.slot == DecorationSlot.effect,
      );
      final box = context.findRenderObject() as RenderBox?;
      final limit = switch (widget.item.slot) {
        DecorationSlot.avatar => 288,
        DecorationSlot.nameplate => 352,
        DecorationSlot.effect => _tier == NChatTier.high ? 768 : 384,
      };
      final target = box != null && box.hasSize && !box.size.isEmpty
          ? box.size * _pixelRatio
          : Size.square(limit.toDouble());
      final buffer = await ui.ImmutableBuffer.fromUint8List(data);
      if (request != _request) {
        buffer.dispose();
        return;
      }
      codec = await ui.instantiateImageCodecWithSize(
        buffer,
        getTargetSize: (width, height) {
          final fitted = applyBoxFit(
            BoxFit.contain,
            Size(width.toDouble(), height.toDouble()),
            target,
          ).destination;
          return _fit(width, height, fitted.longestSide.ceil().clamp(1, limit));
        },
      );
    } on Exception catch (error) {
      _failed(request, error);
      return;
    }
    if (request != _request) {
      codec.dispose();
      return;
    }
    _codec = codec;
    await _decode(request, codec);
  }

  Future<void> _decode(Object request, ui.Codec codec) async {
    _decoding = true;
    final ui.FrameInfo info;
    try {
      info = await codec.getNextFrame();
    } on Exception catch (error) {
      _failed(request, error);
      return;
    }
    if (request != _request) {
      info.image.dispose();
      return;
    }
    _decoding = false;
    _next += info.duration;
    _index++;
    final frame = _frame;
    if (frame != null) {
      final previous = frame.value;
      frame.value = info.image;
      previous.dispose();
      return;
    }
    setState(() => _frame = ValueNotifier(info.image));
    final clock = _clock ??= AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
    )..addListener(_tick);
    clock.duration = _duration;
    clock.forward(from: 0);
  }

  void _failed(Object request, Object error) {
    if (request != _request) return;
    debugPrint('Cosmetic motion: ${error.runtimeType}');
    _finish();
  }

  void _finish() {
    setState(_stop);
    widget.onFinished?.call();
  }

  void _tick() {
    final clock = _clock!;
    // Flutter's interpolation can reach 1 before its status becomes completed.
    if (clock.value >= 1) {
      _finish();
      return;
    }
    final codec = _codec;
    if (codec != null &&
        !_decoding &&
        _index < codec.frameCount &&
        (clock.lastElapsedDuration ?? Duration.zero) >= _next) {
      unawaited(_decode(_request!, codec));
    }
    final parallax = widget.parallax;
    final tilt = _tilt;
    if (parallax == null || tilt == null) return;
    final target = parallax();
    if (target == tilt.value) return;
    final delta = target - tilt.value;
    tilt.value = delta.distanceSquared < .01 ? target : tilt.value + delta * .15;
  }

  void _stop({bool disposing = false}) {
    final key = _visibilityKey;
    if (key != null && (disposing || (!widget.item.original && widget.item.slot != DecorationSlot.nameplate))) {
      VisibilityDetectorController.instance.forget(key);
      _visibilityKey = null;
      _inView = false;
    }
    if (_request == null) return;
    _request = null;
    if (_ticket case final ticket?) {
      CosmeticBudget.release(ticket);
      _ticket = null;
    }
    WidgetsBinding.instance.removeObserver(this);
    _clock?.stop();
    _codec?.dispose();
    _codec = null;
    _frame?.value.dispose();
    _frame?.dispose();
    _frame = null;
    _tilt?.dispose();
    _tilt = null;
    _decoding = false;
    _index = 0;
    _next = Duration.zero;
  }

  @override
  void dispose() {
    _stop(disposing: true);
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slot = widget.item.slot;
    final key = _visibilityKey;
    if (key == null) return _art(slot);
    return VisibilityDetector(
      key: key,
      onVisibilityChanged: _visibilityChanged,
      child: (slot == DecorationSlot.nameplate || widget.item.original) && !_inView
          ? const SizedBox.expand()
          : _art(slot),
    );
  }

  Widget _art(DecorationSlot slot) {
    const fit = BoxFit.contain;
    final alignment = slot == DecorationSlot.nameplate
        ? Alignment.centerRight
        : Alignment.center;
    Widget? still;
    if (widget.showStill || widget.thumbnail) {
      still = Image(
        image: _Thumbnail(widget.item.thumbnail),
        frameBuilder: widget.item.original ? null : switch (slot) {
          DecorationSlot.avatar => CosmeticFrame.avatarFrame,
          DecorationSlot.effect => CosmeticFrame.effectFrame,
          DecorationSlot.nameplate =>
            widget.maskNameplate ? CosmeticFrame.nameplateFrame : null,
        },
        fit: fit,
        alignment: alignment,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
    }
    Widget art = still ?? const SizedBox.shrink();
    final frame = _frame;
    if (frame != null) {
      Widget motion = ValueListenableBuilder<ui.Image>(
        valueListenable: frame,
        builder: (_, image, _) =>
            slot == DecorationSlot.nameplate && !widget.maskNameplate
            ? RawImage(
                image: image,
                alignment: alignment,
                fit: fit,
                filterQuality: FilterQuality.low,
              )
            : CosmeticFrame(
                image: image,
                avatar: slot == DecorationSlot.avatar,
                nameplate: widget.maskNameplate,
              ),
      );
      if (widget.parallax != null) {
        motion = ValueListenableBuilder<Offset>(
          valueListenable: _tilt ??= ValueNotifier(Offset.zero),
          builder: (_, offset, child) =>
              Transform.translate(offset: offset, child: child),
          child: motion,
        );
      }
      art = Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (still != null)
            FadeTransition(opacity: _stillOpacity, child: still),
          FadeTransition(opacity: _fade, child: motion),
        ],
      );
    }
    if (slot == DecorationSlot.effect && frame != null) {
      final image = frame.value;
      art = Align(
        alignment: Alignment.topCenter,
        child: AspectRatio(aspectRatio: image.width / image.height, child: art),
      );
    }
    if (frame == null && _request != null && widget.loadingIndicator != null) {
      art = Stack(
        fit: StackFit.expand,
        children: [
          art,
          Center(child: widget.loadingIndicator),
        ],
      );
    }
    if (slot != DecorationSlot.nameplate) return art;
    return Align(
      alignment: Alignment.centerRight,
      child: AspectRatio(
        aspectRatio: CosmeticArt.nameplateAspect,
        child: ClipRRect(
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(AppRadius.sm),
          ),
          child: art,
        ),
      ),
    );
  }
}

ui.TargetImageSize _fit(int width, int height, int pixels) => width >= height
    ? ui.TargetImageSize(width: width.clamp(1, pixels))
    : ui.TargetImageSize(height: height.clamp(1, pixels));

/// Share one decoded still per content hash, including across chat rows.
class _Thumbnail extends ImageProvider<_Thumbnail> {
  const _Thumbnail(this.asset);
  final CosmeticAsset asset;

  @override
  Future<_Thumbnail> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Thumbnail key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(key._load(decode));

  Future<ImageInfo> _load(ImageDecoderCallback decode) async {
    final bytes = await NovaCosmeticCdnService.instance.load(asset);
    final codec = await decode(
      await ui.ImmutableBuffer.fromUint8List(bytes),
      getTargetSize: (width, height) => _fit(width, height, 384),
    );
    try {
      return ImageInfo(image: (await codec.getNextFrame()).image);
    } finally {
      codec.dispose();
    }
  }

  @override
  bool operator ==(Object other) =>
      other is _Thumbnail && other.asset.sha256 == asset.sha256;

  @override
  int get hashCode => asset.sha256.hashCode;
}
