import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show SynchronousFuture;
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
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
    this.parallax,
  });

  final CosmeticItem item;
  final bool animate, showStill, thumbnail;
  final Object? playId;
  final Duration duration;
  final ValueGetter<Offset>? parallax;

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
      _stop();
    }
    _sync();
  }

  void _sync() {
    if (!widget.animate || widget.thumbnail) {
      _stop();
      return;
    }
    final life = WidgetsBinding.instance.lifecycleState;
    if (widget.duration <= Duration.zero ||
        (life != null && life != AppLifecycleState.resumed) ||
        !TickerMode.valuesOf(context).enabled ||
        AppAnimations.disabled(context)) {
      _played = true;
      _stop();
      return;
    }
    if (_played) return;
    if (Scrollable.maybeOf(context) != null && !_inView) {
      _visibilityKey ??= UniqueKey();
      return;
    }
    _played = true;
    WidgetsBinding.instance.addObserver(this);
    final request = Object();
    _request = request;
    unawaited(_load(request));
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
      } else if (_played) {
        setState(_stop);
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) setState(_stop);
  }

  Future<void> _load(Object request) async {
    final ui.Codec codec;
    try {
      final data = await NovaCosmeticCdnService.instance.load(
        widget.item.motion,
      );
      if (request != _request) return;
      codec = await ui.instantiateImageCodec(data);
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
    clock.duration = widget.duration > ProfileEffectSettings.maxDuration
        ? ProfileEffectSettings.maxDuration
        : widget.duration;
    clock.forward(from: 0);
  }

  void _failed(Object request, Object error) {
    if (request != _request) return;
    debugPrint('Cosmetic motion: ${error.runtimeType}');
    setState(_stop);
  }

  void _tick() {
    final clock = _clock!;
    // Flutter's interpolation can reach 1 before its status becomes completed.
    if (clock.value >= 1) {
      setState(_stop);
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
    if (target != tilt.value) tilt.value += (target - tilt.value) * .15;
  }

  void _stop() {
    final key = _visibilityKey;
    if (key != null) {
      VisibilityDetectorController.instance.forget(key);
      _visibilityKey = null;
      _inView = false;
    }
    if (_request == null) return;
    _request = null;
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
    _stop();
    _clock?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final slot = widget.item.slot;
    final fit = slot == DecorationSlot.nameplate
        ? BoxFit.cover
        : BoxFit.contain;
    final alignment = slot == DecorationSlot.nameplate
        ? Alignment.centerRight
        : Alignment.center;
    Widget? still;
    if (widget.showStill || widget.thumbnail) {
      still = Image(
        image: _Thumbnail(widget.item.thumbnail),
        frameBuilder: switch (slot) {
          DecorationSlot.avatar => CosmeticFrame.avatarFrame,
          DecorationSlot.effect => CosmeticFrame.effectFrame,
          DecorationSlot.nameplate => null,
        },
        fit: fit,
        alignment: alignment,
        excludeFromSemantics: true,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      );
      if (!widget.thumbnail && slot == DecorationSlot.effect) {
        still = ShaderMask(
          shaderCallback: _rim,
          blendMode: BlendMode.dstIn,
          child: still,
        );
      }
    }
    Widget art = still ?? const SizedBox.shrink();
    final frame = _frame;
    if (frame != null) {
      Widget motion = ValueListenableBuilder<ui.Image>(
        valueListenable: frame,
        builder: (_, image, _) => slot == DecorationSlot.nameplate
            ? RawImage(
                image: image,
                alignment: alignment,
                fit: fit,
                filterQuality: FilterQuality.low,
              )
            : CosmeticFrame(
                image: image,
                avatar: slot == DecorationSlot.avatar,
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
    if (slot == DecorationSlot.effect && !widget.thumbnail) {
      // Keep the rim mask and motion on the same V3.1 portrait canvas.
      art = Align(
        alignment: Alignment.topCenter,
        child: AspectRatio(aspectRatio: 270 / 528, child: art),
      );
    }
    final key = _visibilityKey;
    if (key == null) return art;
    return VisibilityDetector(
      key: key,
      onVisibilityChanged: _visibilityChanged,
      child: art,
    );
  }
}

ui.Shader _rim(Rect rect) => ui.Gradient.radial(
  const Offset(.5, .5),
  .64,
  const [Color(0x00000000), Color(0x00000000), Color(0xADFFFFFF)],
  const [0, .66, 1],
  TileMode.clamp,
  Matrix4.diagonal3Values(rect.width, rect.height, 1).storage,
);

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
    final codec = await decode(await ui.ImmutableBuffer.fromUint8List(bytes));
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
