import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';

abstract final class AppAnimations {
  static const double defaultIntensity = 1.0;
  static const double lowBatteryCeiling = 0.25;

  static double get _userIntensity =>
      (currentUserSettings?.animationIntensity ?? defaultIntensity).clamp(
        0.0,
        1.0,
      );

  static double get intensity {
    if (currentUserSettings?.reduceMotion == true ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations)
      return 0;
    final user = _userIntensity;
    final autoReduce = currentUserSettings?.autoReduceOnLowBattery ?? true;
    if (autoReduce && isLowBattery && user > lowBatteryCeiling) {
      return lowBatteryCeiling;
    }
    return user;
  }

  static bool get reduce => intensity <= 0.0;

  static bool disabled(BuildContext context) =>
      reduce || MediaQuery.disableAnimationsOf(context);

  static Duration _scaled(int baseMs) =>
      Duration(milliseconds: (baseMs * intensity).round());

  static Duration get fast => _scaled(120);
  static Duration get normal => _scaled(220);
  static Duration get slow => _scaled(320);
  static Duration get page => _scaled(280);
  static Duration get pageReverse => _scaled(220);

  static const Curve curve = Curves.easeOutCubic;
  static const Curve enter = Curves.easeOutQuart;
}
