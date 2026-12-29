import 'dart:math' as math;

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:material_ui/material_ui.dart';

abstract final class NovaMotion {
  static const press = Duration(milliseconds: 110);
  static const micro = Duration(milliseconds: 160);
  static const content = Duration(milliseconds: 220);
  static const navigation = Duration(milliseconds: 280);
  static const complex = Duration(milliseconds: 360);
  static const Curve spring = _NovaSpring();
  static const Curve standard = Curves.easeOutCubic;
  static const Curve enter = Curves.easeOutQuart;

  static double get intensity {
    final prefs = currentUserSettings;
    if (prefs?.reduceMotion == true ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations) {
      return 0;
    }
    final ceiling = isLowBattery && (prefs?.autoReduceOnLowBattery ?? true)
        ? .25
        : 1.0;
    return (prefs?.animationIntensity ?? 1.0).clamp(0.0, ceiling);
  }

  static Duration duration(BuildContext context, Duration normal) =>
      MediaQuery.disableAnimationsOf(context) ||
          !TickerMode.valuesOf(context).enabled
      ? Duration.zero
      : normal * intensity;

  static Duration get settle => complex * intensity;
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
