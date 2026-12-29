import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/theme/app_tokens.dart';

/// Subtle, spring-driven scale feedback that never triggers layout passes
/// and never rebuilds its [child] while animating.
///
/// The internal [AnimationController] is allocated lazily on the first
/// animated transition, so idle items inside large scrollable lists incur
/// zero ticker overhead.
class AppBounce extends StatefulWidget {
  const AppBounce({
    super.key,
    required this.child,
    this.pressed = false,
    this.pressedScale = defaultPressedScale,
    this.alignment = Alignment.center,
    this.enabled = true,
    this.respectReducedMotion = true,
    this.repaintBoundary = false,
    this.pressSpring = defaultPressSpring,
    this.releaseSpring = defaultReleaseSpring,
  });

  static const double defaultPressedScale = 0.975;
  static const double minSafeScale = 0.92;

  /// Crisp, non-wobbly spring for press-down.
  static const SpringDescription defaultPressSpring = SpringDescription(
    mass: 1.0,
    stiffness: 620.0,
    damping: 36.0,
  );

  /// Natural, gently damped spring for release recovery.
  static const SpringDescription defaultReleaseSpring = SpringDescription(
    mass: 1.0,
    stiffness: 460.0,
    damping: 34.0,
  );

  final Widget child;
  final bool pressed;
  final double pressedScale;
  final AlignmentGeometry alignment;
  final bool enabled;
  final bool respectReducedMotion;
  final bool repaintBoundary;
  final SpringDescription pressSpring;
  final SpringDescription releaseSpring;

  @override
  State<AppBounce> createState() => _AppBounceState();
}

class _AppBounceState extends State<AppBounce>
    with SingleTickerProviderStateMixin {
  AnimationController? _controller;
  double _currentTarget = 1.0;

  double _targetFor(AppBounce w) => (w.enabled && w.pressed)
      ? w.pressedScale.clamp(AppBounce.minSafeScale, 1.0)
      : 1.0;

  bool _reduceMotion(BuildContext context) {
    if (!widget.respectReducedMotion) return false;
    return AppAnimations.reduce || MediaQuery.disableAnimationsOf(context);
  }

  AnimationController _ensureController() {
    return _controller ??= AnimationController.unbounded(
      vsync: this,
      value: 1.0,
    );
  }

  void _animateTo(
    double target, {
    required bool pressing,
    required bool reduced,
  }) {
    _currentTarget = target;
    if (reduced) {
      if (_controller != null) {
        _controller!.stop();
        _controller!.value = target;
      }
      return;
    }
    if (_controller == null && (target - 1.0).abs() < 0.0005) {
      return;
    }
    final ctrl = _ensureController();
    final from = ctrl.value;
    if ((from - target).abs() < 0.0005 && !ctrl.isAnimating) {
      ctrl.value = target;
      return;
    }
    final spring = pressing ? widget.pressSpring : widget.releaseSpring;
    final sim = SpringSimulation(
      spring,
      from,
      target,
      ctrl.velocity,
      tolerance: const Tolerance(distance: 0.0008, velocity: 0.005),
    );
    ctrl.animateWith(sim);
  }

  @override
  void initState() {
    super.initState();
    _currentTarget = _targetFor(widget);
  }

  @override
  void didUpdateWidget(covariant AppBounce oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextTarget = _targetFor(widget);
    if ((nextTarget - _currentTarget).abs() > 0.0005 ||
        oldWidget.enabled != widget.enabled) {
      final reduced = _reduceMotion(context);
      _animateTo(
        nextTarget,
        pressing: nextTarget < _currentTarget,
        reduced: reduced,
      );
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = widget.repaintBoundary
        ? RepaintBoundary(child: widget.child)
        : widget.child;

    // Keep the gesture subtree mounted when the first press creates a ticker.
    final disabled = !widget.enabled || _reduceMotion(context);
    final animation = _controller ?? AlwaysStoppedAnimation(_currentTarget);
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, staticChild) {
        final scale = disabled
            ? 1.0
            : animation.value.clamp(AppBounce.minSafeScale, 1.025);
        return Transform.scale(
          scale: scale,
          alignment: widget.alignment,
          child: staticChild,
        );
      },
    );
  }
}
