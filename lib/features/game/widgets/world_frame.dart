import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

abstract final class WorldPalette {
  static const night = Color(0xff18243e);
  static const dusk = Color(0xff344967);
  static const gold = Color(0xffe4c994);
  static const ivory = Color(0xfff6efdc);
  static const cyan = Color(0xff98e2ed);
  static const pale = Color(0xffc5d6e5);
}

class WorldFrame extends StatelessWidget {
  const WorldFrame({required this.child, super.key});
  final Widget child;

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarContrastEnforced: false,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarIconBrightness: Brightness.light,
    ),
    child: Scaffold(
      backgroundColor: WorldPalette.night,
      resizeToAvoidBottomInset: false,
      body: SizedBox.expand(child: child),
    ),
  );
}
