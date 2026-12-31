import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:material_ui/material_ui.dart';
import 'package:visibility_detector/visibility_detector.dart';

import '../presentation/badge_labels.dart';

enum BadgeMotion { still, profile, preview, unlock, promotion }

/// The whole effect has one finite timeline. Pointer tracking updates only this
/// boundary; holding still, settling, or leaving a route costs no idle frames.
class BadgeReveal extends StatefulWidget {
  const BadgeReveal({
    super.key,
    required this.id,
    required this.rarity,
    required this.motion,
    required this.child,
  });

  final String id, rarity;
  final BadgeMotion motion;
  final Widget child;

  @override
  State<BadgeReveal> createState() => _BadgeRevealState();
}

class _BadgeRevealState extends State<BadgeReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  Offset _tilt = Offset.zero;
  bool _started = false, _tracking = false, _returning = false;
  bool _visible = false, _enabled = false;
  Key? _visibility;
  NChatTier _tier = NChatTier.high;

  bool get _profile => widget.motion == BadgeMotion.profile;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, value: 1);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tier = NChatPerformance.effectsTier(context);
    _enabled = _tier != NChatTier.lite &&
        !AppAnimations.disabled(context) &&
        NChatPerformance.active(context) &&
        ModalRoute.isCurrentOf(context) != false;
    if (!_enabled) {
      _settle();
      _started = true;
      return;
    }
    if (Scrollable.maybeOf(context) != null) {
      _visibility ??= UniqueKey();
    } else if (_visibility case final key?) {
      VisibilityDetectorController.instance.forget(key);
      _visibility = null;
      _visible = false;
    }
    if (!_started && (_visibility == null || _visible)) _play();
  }

  void _settle() {
    _tilt = Offset.zero;
    _tracking = _returning = false;
    if (_pulse.isAnimating || _pulse.value != 1) _pulse.value = 1;
  }

  void _visibilityChanged(VisibilityInfo info) {
    final visible = !info.visibleBounds.isEmpty;
    if (!mounted || visible == _visible) return;
    _visible = visible;
    if (!visible) {
      if (_tracking) {
        setState(_settle);
      } else {
        _settle();
      }
    } else if (!_started && _enabled) {
      _play();
    }
  }

  @override
  void dispose() {
    if (_visibility case final key?) {
      VisibilityDetectorController.instance.forget(key);
    }
    _pulse.dispose();
    super.dispose();
  }

  void _play() {
    if (!_enabled) return;
    _started = true;
    _tracking = _returning = false;
    _tilt = Offset.zero;
    _pulse.duration = AppAnimations.slow * (_profile ? 1.6 : 2.6);
    _pulse.forward(from: 0);
  }

  void _track(Offset pointer) {
    if (!_enabled || (_visibility != null && !_visible)) return;
    _started = true;
    final size = context.size!;
    if (size.isEmpty) return;
    final offset = Offset(
      (2 * pointer.dx / size.width - 1).clamp(-1.0, 1.0),
      (2 * pointer.dy / size.height - 1).clamp(-1.0, 1.0),
    );
    if (_tracking && offset == _tilt) return;
    _pulse.stop();
    setState(() {
      _tracking = true;
      _tilt = offset;
    });
  }

  void _release() {
    if (!_tracking) return;
    _tracking = false;
    _returning = true;
    _pulse.duration = AppAnimations.slow;
    _pulse.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!_enabled) return widget.child;
    final style = _Light.forBadge(context, widget.id, widget.rarity);
    final points = _tier == NChatTier.high ? style.points : style.points ~/ 2;
    Widget result = AnimatedBuilder(
      animation: _pulse,
      child: widget.child,
      builder: (context, child) {
        final t = _pulse.value;
        if (!_tracking && t == 1) return child!;
        final manual = _tracking || _returning;
        final strength = _tracking ? 1.0 : 1 - NovaMotion.spring.transform(t);
        final tilt = manual ? _tilt * strength : Offset.zero;
        final reveal = NovaMotion.spring.transform((t * 1.6).clamp(0.0, 1.0));
        final promotion = widget.motion == BadgeMotion.promotion;
        final scale = manual
            ? 1 + .045 * strength
            : 1 - (_profile ? .16 : .54) * (1 - reveal);
        final angle = manual ? 0.0 : (promotion ? 1.2 : .45) * (1 - reveal);
        final pivot = Matrix4.identity()
          ..setEntry(3, 2, .0018)
          ..rotateX(-tilt.dy * .32 - angle * .35)
          ..rotateY(tilt.dx * .36 + angle)
          ..scaleByDouble(scale, scale, 1, 1);
        final beam = manual ? tilt.dx * .86 : t * 3.6 - 1.8;
        final opacity = manual ? strength.clamp(0.0, 1.0) : 1.0;
        final art = Transform(
          alignment: Alignment.center,
          transform: pivot,
          child: ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (bounds) => LinearGradient(
              begin: Alignment(beam - .42, -.14 + tilt.dy * .6),
              end: Alignment(beam + .42, .14 + tilt.dy * .6),
              colors: [
                Colors.transparent,
                style.primary.withValues(alpha: opacity * .16),
                Colors.white.withValues(alpha: opacity * (style.rare ? .55 : .33)),
                style.secondary.withValues(alpha: opacity * .14),
                Colors.transparent,
              ],
              stops: const [0, .32, .5, .64, 1],
            ).createShader(bounds),
            child: child,
          ),
        );
        if (_profile || manual || t >= .86) return art;
        return CustomPaint(
          foregroundPainter: _Burst(t / .86, style, promotion, points),
          child: art,
        );
      },
    );
    if (widget.motion == BadgeMotion.preview) {
      result = MouseRegion(
        onHover: (event) => _track(event.localPosition),
        onExit: (_) => _release(),
        child: GestureDetector(
          onPanStart: (details) => _track(details.localPosition),
          onPanUpdate: (details) => _track(details.localPosition),
          onPanEnd: (_) => _release(),
          onPanCancel: _release,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              customBorder: const CircleBorder(),
              enableFeedback: false,
              onTap: () {
                if (currentUserSettings?.hapticFeedback != false) {
                  HapticFeedback.selectionClick();
                }
                _play();
              },
              child: result,
            ),
          ),
        ),
      );
    }
    result = RepaintBoundary(child: result);
    final key = _visibility;
    if (key == null) return result;
    return VisibilityDetector(
      key: key,
      onVisibilityChanged: _visibilityChanged,
      child: result,
    );
  }
}

class _Light {
  const _Light(this.primary, this.secondary, this.points);

  final Color primary, secondary;
  final int points;
  bool get rare => points > 8;

  factory _Light.forBadge(BuildContext context, String id, String rarity) {
    final colors = context.appColors;
    return switch (id) {
      'nova_god' => _Light(colors.warning, colors.iris, 18),
      'nova_legend' || 'nova_achievements_legend' =>
        _Light(colors.warning, colors.sky, 14),
      'nova_celestial' => _Light(colors.sky, colors.iris, 12),
      _ => switch (rarity) {
        'mythic' => _Light(colors.peach, colors.iris, 16),
        'legendary' => _Light(colors.warning, colors.peach, 12),
        _ => _Light(badgeRarityColor(context, rarity), colors.accent, 8),
      },
    };
  }
}

class _Burst extends CustomPainter {
  const _Burst(this.progress, this.style, this.promotion, this.points);

  final double progress;
  final _Light style;
  final bool promotion;
  final int points;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide;
    final center = size.center(Offset.zero);
    final paint = Paint()..strokeCap = StrokeCap.round;
    final travel = Curves.easeOutCubic.transform(progress);
    final light = math.sin(progress * math.pi);
    if (promotion || style.rare) {
      paint
        ..style = PaintingStyle.stroke
        ..color = style.primary.withValues(alpha: light * .4)
        ..strokeWidth = side * .018 * (1 - progress);
      canvas.drawCircle(center, side * (.22 + travel * .26), paint);
    }
    paint.style = PaintingStyle.fill;
    for (var i = 0; i < points; i++) {
      final ray = Offset.fromDirection(i * math.pi * 2 / points + .18);
      final radius = .2 + travel * (i.isEven ? .29 : .24);
      final point = center + ray * (side * radius);
      final color = i.isEven ? style.primary : style.secondary;
      final width = side * light * (i.isEven ? .022 : .016);
      paint.color = color.withValues(alpha: light);
      if (i.isEven) {
        paint.strokeWidth = width;
        canvas.drawLine(point, point - ray * (width * 3), paint);
      } else {
        canvas.drawCircle(point, width, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Burst old) =>
      old.progress != progress || old.style != style ||
      old.promotion != promotion || old.points != points;
}
