import 'dart:math' as math;

import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:material_ui/material_ui.dart';

abstract final class NovaMotion {
  /// Position and scale only: the spring crosses its target before settling.
  static const Curve spring = _NovaSpring();
  static Duration get settle =>
      Duration(milliseconds: (360 * AppAnimations.intensity).round());
}

/// Unit step response of a damped spring, sampled in time rather than frames.
class _NovaSpring extends Curve {
  const _NovaSpring();

  @override
  double transformInternal(double t) {
    final phase = 8 * t;
    return 1 - math.exp(-phase) * (math.cos(phase) + math.sin(phase));
  }
}
