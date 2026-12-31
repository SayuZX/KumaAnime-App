import 'dart:async';
import 'dart:math' as math;

import 'package:kumaanime/core/messages/nova_greeting.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_room/animations/message_animation.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:material_ui/material_ui.dart';

export 'package:kumaanime/core/messages/nova_greeting.dart';

extension NovaGreetingLabel on NovaGreeting {
  String label(BuildContext context) {
    final id = Localizations.localeOf(context).languageCode == 'id';
    return switch (this) {
      NovaGreeting.waving => id ? 'Kelinci melambai' : 'Waving Bunny',
      NovaGreeting.hello => id ? 'Kelinci menyapa' : 'Hello Bunny',
      NovaGreeting.happy => id ? 'Kelinci ceria' : 'Happy Bunny',
      NovaGreeting.peek => id ? 'Kelinci cilukba' : 'Peek-a-boo Bunny',
      NovaGreeting.heart => id ? 'Kelinci penuh cinta' : 'Heart Bunny',
    };
  }
}

/// Original Nova pack retained for existing messages and the sticker tray.
class NovaGreetingSticker extends StatefulWidget {
  const NovaGreetingSticker({
    super.key,
    required this.greeting,
    required this.size,
    this.loop = false,
  });

  final NovaGreeting greeting;
  final double size;
  final bool loop;

  @override
  State<NovaGreetingSticker> createState() => _GreetingStickerState();
}

class _GreetingStickerState extends State<NovaGreetingSticker>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const _assets = 'assets/img/greetings';
  late final _motion = AnimationController(
    vsync: this,
    duration: NovaMotion.complex * 9,
  );
  final _settings = NChatSettings.instance;
  bool _visible = false;
  final _visibilityKey = UniqueKey();
  bool _onScreen = false;
  bool _track = false;
  bool _lite = false;
  Timer? _preview;
  bool _foreground = true;
  double _intensity = 0;
  bool get _enabled => _intensity > 0 && _settings.flag('animateStickers');

  @override
  void initState() {
    super.initState();
    final binding = WidgetsBinding.instance..addObserver(this);
    _settings.changes('animateStickers').addListener(_preferenceChanged);
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible =
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _track = Scrollable.maybeOf(context) != null;
    _lite = NChatPerformance.watch(context) == NChatTier.lite;
    _intensity = roomMotion(context) == Duration.zero
        ? 0
        : NChatLook.of(context).animationIntensity / 100 * NovaMotion.intensity;
    _syncMotion();
  }

  @override
  void didUpdateWidget(NovaGreetingSticker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.greeting != widget.greeting ||
        oldWidget.loop != widget.loop) {
      _motion.reset();
      _syncMotion();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncMotion();
  }

  void _preferenceChanged() {
    _syncMotion();
    setState(() {});
  }

  void _syncMotion() {
    if (!_visible || !_foreground || !_enabled || _track && !_onScreen || _lite && _preview == null) {
      _motion.stop();
    } else if (!_motion.isAnimating) {
      if (widget.loop) {
        _motion.repeat();
      } else if (!_motion.isCompleted) {
        _motion.forward();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _settings.changes('animateStickers').removeListener(_preferenceChanged);
    VisibilityDetectorController.instance.forget(_visibilityKey);
    _preview?.cancel();
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget art = _art(context);
    if (_lite && _enabled) {
      art = Listener(onPointerDown: (_) {
        _preview?.cancel();
        _preview = Timer(_motion.duration!, () {
          _preview = null;
          _syncMotion();
        });
        _motion.reset();
        _syncMotion();
      }, child: art);
    }
    if (!_track || !_visible) return art;
    return VisibilityDetector(
      key: _visibilityKey,
      onVisibilityChanged: (info) {
        if (!mounted) return;
        _onScreen = !info.visibleBounds.isEmpty;
        _syncMotion();
      },
      child: art,
    );
  }

  Widget _art(BuildContext context) {
    final size = widget.size;
    final greeting = widget.greeting;
    final enabled = _enabled;
    final paw = greeting == NovaGreeting.waving
        ? Image.asset('$_assets/paw.webp', excludeFromSemantics: true)
        : null;
    return Semantics(
      image: true,
      label: greeting.label(context),
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: size,
          child: AnimatedBuilder(
            animation: _motion,
            child: Image.asset(
              '$_assets/${greeting.name}.webp',
              cacheWidth: size >= 128 ? null : (size * MediaQuery.devicePixelRatioOf(context)).ceil().clamp(1, 512),
              excludeFromSemantics: true,
              fit: BoxFit.contain,
            ),
            builder: (context, body) {
              final t = enabled ? _motion.value : 0.0;
              final phase = 2 * math.pi * t;
              final lift = (1 - math.cos(phase)) * _intensity;
              final bounce = math.sin(phase * 2) * lift;
              final (rise, tilt, scale) = switch (greeting) {
                NovaGreeting.happy => (.03 * bounce.abs(), .04 * bounce, 1.0),
                NovaGreeting.heart => (0.0, 0.0, 1 + lift * .022),
                NovaGreeting.peek => (-lift * .035, -.075 * lift, 1.0),
                NovaGreeting.hello => (0.0, .065 * bounce, 1.0),
                NovaGreeting.waving => (0.0, -.015 * lift, 1.0),
              };
              return Transform.translate(
                offset: Offset(0, -size * (.013 * lift + rise)),
                child: Transform.rotate(
                  angle: tilt,
                  child: Transform.scale(
                    scale: scale,
                    child: Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        body!,
                        // The paw is a 160×192 layer on a 512×512 artboard.
                        // Rotate about its cuff, not the centre of the mitten.
                        if (paw != null)
                          Positioned(
                            left: size * 326 / 512,
                            top: size * 281 / 512,
                            width: size * 160 / 512,
                            height: size * 192 / 512,
                            child: Transform.rotate(
                              alignment: const Alignment(-.4, .67),
                              angle: _wave(t) * _intensity,
                              child: paw,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  double _wave(double t) {
    if (t >= .66) return 0;
    final phase = math.pi * t / .66;
    return .29 * math.sin(phase) * math.sin(phase * 6);
  }
}
