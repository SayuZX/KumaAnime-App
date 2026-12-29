import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/animations/nova_motion.dart';

abstract final class AppAnimations {
  static double get intensity => NovaMotion.intensity;
  static bool get reduce => intensity <= 0.0;

  static bool disabled(BuildContext context) =>
      reduce || MediaQuery.disableAnimationsOf(context);

  static Duration get fast => NovaMotion.press * intensity;
  static Duration get normal => NovaMotion.content * intensity;
  static Duration get slow => NovaMotion.complex * intensity;
  static Duration get page => NovaMotion.navigation * intensity;
  static Duration get pageReverse => NovaMotion.content * intensity;

  static const Curve curve = NovaMotion.standard;
  static const Curve enter = NovaMotion.enter;
}
