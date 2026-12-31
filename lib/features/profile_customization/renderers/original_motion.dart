import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/animation/cosmetic_art.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/cosmetics/models/cosmetic_item.dart';
import 'package:kumaanime/features/cosmetics/services/cosmetic_cdn_service.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../animations/entrance.dart';
import '../services/apng_decoder.dart';

/// A single clock starts after all first frames are ready. Network order must
/// never shift the relative start of the intro and the particle layers.
class OriginalMotion extends StatefulWidget {
  const OriginalMotion({super.key, required this.item, this.loadingIndicator,
    this.onFinished, this.limit, this.parallax});

  final CosmeticItem item;
  final Widget? loadingIndicator;
  final VoidCallback? onFinished;
  final Duration? limit;
  final ValueGetter<Offset>? parallax;

  @override
  State<OriginalMotion> createState() => _OriginalMotionState();
}

class _OriginalMotionState extends State<OriginalMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _visibility = UniqueKey();
  final _settings = DecorationController.instance.settings;
  late final Ticker _ticker = createTicker(_tick);
  _Scene? _scene;
  VoidCallback? _ticket;
  bool _visible = false, _foreground = true, _failed = false;
  bool get _avatar => widget.item.slot == DecorationSlot.avatar;
  bool get _tracked => !_avatar && Scrollable.maybeOf(context) != null;
  int _resolution = 0;

  @override
  void initState() {
    super.initState();
    final state = WidgetsBinding.instance.lifecycleState;
    _foreground = state == null || state == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _settings.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(OriginalMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.item != widget.item) {
      _stop();
      _failed = false;
    }
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _changed();
  }

  void _changed() {
    if (mounted) setState(_sync);
  }

  void _visibilityChanged(VisibilityInfo info) {
    final visible = !info.visibleBounds.isEmpty;
    if (visible == _visible) return;
    _visible = visible;
    scheduleMicrotask(_changed);
  }

  void _sync() {
    final prefs = _settings.value;
    final tier = NChatPerformance.watch(context);
    final disabled = prefs.reduceMotion || prefs.batterySaver || prefs.dataSaver;
    if (!_foreground || (_tracked && !_visible) || !NChatPerformance.active(context) ||
        ModalRoute.isCurrentOf(context) == false || AppAnimations.disabled(context) ||
        disabled) {
      _stop();
      return;
    }
    final balanced = prefs.quality == AnimationQuality.balanced ||
        (prefs.quality == AnimationQuality.automatic && tier != NChatTier.high);
    final resolution = switch (tier) {
      NChatTier.lite => _avatar ? 144 : 360,
      _ when balanced => _avatar ? 240 : 576,
      _ => _avatar ? 1000 : 1760,
    };
    if (_resolution != resolution) _stop();
    if (_ticket != null || _failed) return;
    _resolution = resolution;
    final limit = switch (tier) {
      NChatTier.lite => 1,
      _ when balanced => 2,
      _ => 4,
    };
    late final VoidCallback ticket;
    ticket = _ticket = () {
      // A ticket can be issued during build, before the avatar has a size.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && identical(_ticket, ticket) && _scene == null) unawaited(_start());
      });
      SchedulerBinding.instance.ensureVisualUpdate();
    };
    if (!CosmeticBudget.request(ticket, _cancel, limit: limit, priority: !_avatar)) {
      _ticket = null;
    }
  }

  Future<void> _start() async {
    final size = context.size;
    if (size == null || size.isEmpty) {
      _cancel();
      return;
    }
    final dimension = math.min(_resolution, (size.longestSide * View.of(context).devicePixelRatio).ceil());
    final scene = _scene = _Scene(widget.item, math.max(1, dimension));
    try {
      await scene.prepare();
      if (_scene != scene) return;
      if (scene.error case final failure?) {
        _fail(failure);
        return;
      }
      scene.paintAt(Duration.zero, Offset.zero);
      _ticker.start();
      setState(() {});
    } on Object catch (error) {
      if (_scene == scene) _fail(error);
    }
  }

  void _tick(Duration elapsed) {
    final scene = _scene!;
    if (scene.error != null) {
      _fail(scene.error!);
      return;
    }
    if ((widget.limit != null && elapsed >= widget.limit!) || scene.finished(elapsed)) {
      _cancel();
      widget.onFinished?.call();
      return;
    }
    scene.paintAt(elapsed, widget.parallax?.call() ?? Offset.zero);
  }

  void _fail(Object error) {
    debugPrint('Original cosmetic ${widget.item.id}: ${error.runtimeType}');
    _failed = true;
    _cancel();
    widget.onFinished?.call();
  }

  void _cancel() {
    if (!mounted) return;
    _failed = true;
    setState(_stop);
  }

  void _stop() {
    final ticket = _ticket;
    if (ticket == null) return;
    _ticket = null;
    CosmeticBudget.release(ticket);
    _ticker.stop();
    _scene?.dispose();
    _scene = null;
  }

  @override
  void dispose() {
    _settings.removeListener(_changed);
    WidgetsBinding.instance.removeObserver(this);
    VisibilityDetectorController.instance.forget(_visibility);
    _stop();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scene = _scene;
    final art = scene != null && _ticker.isActive
        ? CustomPaint(painter: _ScenePainter(scene), size: Size.infinite)
        : Stack(fit: StackFit.expand, children: [
            if (_avatar) CosmeticArt(item: widget.item, thumbnail: true),
            if (_ticket != null && widget.loadingIndicator != null)
              Center(child: widget.loadingIndicator),
          ]);
    if (!_tracked) return art;
    return VisibilityDetector(key: _visibility, onVisibilityChanged: _visibilityChanged, child: art);
  }
}

class _Scene extends ChangeNotifier {
  _Scene(CosmeticItem item, int dimension)
      : avatar = item.slot == DecorationSlot.avatar,
        tracks = [
          if (item.layers.isEmpty) _Track(item.motion, null, dimension),
          for (final layer in item.layers) _Track(layer.motion, layer, dimension),
        ];

  final bool avatar;
  final List<_Track> tracks;
  Offset offset = Offset.zero;
  Object? error;

  Future<void> prepare() async {
    // Keep the transient isolate copies of large PNGs bounded.
    for (var i = 0; i < tracks.length; i += 2) {
      await Future.wait([tracks[i].open(), if (i + 1 < tracks.length) tracks[i + 1].open()]);
      if (tracks.first.disposed) return;
      error ??= tracks[i].error;
      if (i + 1 < tracks.length) error ??= tracks[i + 1].error;
      if (error != null) return;
    }
  }

  bool finished(Duration elapsed) => !avatar && tracks.every((track) {
    final layer = track.layer!;
    return !layer.loop && elapsed.inMilliseconds >= layer.start + layer.duration;
  });

  void paintAt(Duration elapsed, Offset target) {
    var changed = false;
    if (offset != target) {
      final delta = target - offset;
      offset = delta.distanceSquared < .01 ? target : offset + delta * .15;
      changed = true;
    }
    for (final track in tracks) {
      changed = track.advance(elapsed) || changed;
      error ??= track.error;
    }
    if (changed) notifyListeners();
  }

  @override
  void dispose() {
    for (final track in tracks) { track.dispose(); }
    super.dispose();
  }
}

typedef _Frame = ({ui.Image image, Duration duration});

class _Track {
  _Track(this.asset, this.layer, this.dimension);

  final CosmeticAsset asset;
  final CosmeticLayer? layer;
  final int dimension;
  ApngDecoder? _decoder;
  _Frame? _pending;
  ui.Image? image;
  bool disposed = false, _busy = false;
  int _cycle = 0, _frames = 0, _deadline = 0;
  Object? error;

  Future<void> open() async {
    if (disposed) return;
    final bytes = await NovaCosmeticCdnService.instance.load(asset);
    if (disposed) return;
    final decoder = await ApngDecoder.open(bytes, maxDimension: dimension);
    if (disposed) {
      decoder.dispose();
      return;
    }
    _decoder = decoder;
    await _prepare(decoder);
  }

  Future<void> _prepare(ApngDecoder decoder) async {
    final cycle = _cycle;
    _busy = true;
    try {
      final next = await decoder.nextFrame();
      if (disposed || _cycle != cycle) {
        next.image.dispose();
        if (!disposed) decoder.rewind();
      } else {
        _pending = next;
      }
    } on Object catch (failure) {
      if (!disposed) error = failure;
    } finally {
      _busy = false;
    }
  }

  bool advance(Duration elapsed) {
    final timing = layer;
    var time = elapsed.inMicroseconds;
    var changed = false;
    if (disposed) return false;
    if (timing != null) {
      final ms = elapsed.inMilliseconds;
      if (ms < timing.start) return false;
      final position = timing.position(ms);
      if (position == null && !timing.loop) {
        dispose();
        return true;
      }
      // Prime the next intro during loopDelay, without drawing in the gap.
      final cycle = position?.cycle ?? (ms - timing.start) ~/ (timing.duration + timing.loopDelay) + 1;
      if (_cycle != cycle) {
        _cycle = cycle;
        _deadline = _frames = 0;
        image?.dispose();
        image = null;
        _pending?.image.dispose();
        _pending = null;
        if (!_busy) _decoder!.rewind();
        changed = true;
      }
      time = position == null ? -1 : position.offset * 1000 + time % 1000;
    }
    final decoder = _decoder!;
    if (time >= _deadline && _pending != null) {
      final frame = _pending!;
      _pending = null;
      image?.dispose();
      image = frame.image;
      _frames++;
      _deadline += frame.duration.inMicroseconds;
      changed = true;
    }
    if (!_busy && _pending == null && error == null &&
        (decoder.playCount == 0 || _frames < decoder.playCount * decoder.frameCount)) {
      unawaited(_prepare(decoder));
    }
    return changed;
  }

  void dispose() {
    disposed = true;
    _decoder?.dispose();
    _decoder = null;
    image?.dispose();
    image = null;
    _pending?.image.dispose();
    _pending = null;
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter(this.scene) : super(repaint: scene);
  final _Scene scene;
  final _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final alignment = scene.avatar ? Alignment.center : Alignment.topCenter;
    for (final track in scene.tracks) {
      final image = track.image;
      if (image == null) continue;
      final source = Size(image.width.toDouble(), image.height.toDouble());
      final fitted = applyBoxFit(BoxFit.contain, source, size).destination;
      canvas.drawImageRect(image, Offset.zero & source,
          alignment.inscribe(fitted, scene.offset & size), _paint);
    }
  }

  @override
  bool shouldRepaint(_ScenePainter oldDelegate) => oldDelegate.scene != scene;
}
