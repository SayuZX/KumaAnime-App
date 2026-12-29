import 'dart:math' as math;

import 'package:flutter/animation.dart';
import 'package:flutter/physics.dart';

/// OpenTune OpeningReveal and AppRoot use the same eased dive for the
/// foreground aperture and the page behind it. Time is counted in microseconds
/// so 90 Hz and 120 Hz displays don't lose fractional milliseconds per frame.
abstract final class OpeningMotion {
  static const _settle = 620000;
  static const _beat = 60000;
  static const _dive = 900000;
  static const diveStart = _settle + _beat;
  static const end = diveStart + _dive;
  static const maxFrame = 25000;
  static const _settleCurve = Cubic(.2, 0, 0, 1);
  static const _diveCurve = Cubic(.6, 0, .85, .35);

  // Only the system-to-saved theme blend needs a spring. Critical damping
  // prevents a brightness overshoot without altering the two reference curves.
  static final _surface = SpringSimulation(
    const SpringDescription(mass: 1, stiffness: 225, damping: 30),
    0,
    1,
    0,
  );

  static double surfaceAt(int time) =>
      time >= _settle ? 1 : _surface.x(time / Duration.microsecondsPerSecond);

  static double settleAt(int time) =>
      time >= _settle ? 1 : _settleCurve.transform(time / _settle);

  static double diveAt(int time) =>
      time <= diveStart ? 0 : _diveCurve.transform((time - diveStart) / _dive);

  static double pageScale(double dive) => 1 + .14 * (1 - dive) * (1 - dive);

  static double markScale(double settle, double dive) =>
      (1 + .05 * settle) *
      (dive == 0 ? 1 : math.pow(90, dive * dive).toDouble());

  static double smooth(double start, double end, double value) {
    final t = ((value - start) / (end - start)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}
