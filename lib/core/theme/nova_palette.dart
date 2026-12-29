import 'package:material_ui/material_ui.dart';

/// Source colors. The theme resolves readable ink against the actual surfaces,
/// including custom accents and the user's system palette.
abstract final class NovaPalette {
  static const lightAccent = Color(0xff5968d9);
  static const darkAccent = Color(0xff929cff);
  static const light = (
    background: Color(0xfff5f5f7),
    surface: Color(0xffffffff),
    inset: Color(0xffebebef),
    elevated: Color(0xfff0f0f3),
    highest: Color(0xffe7e7ec),
    text: Color(0xff1d1d1f),
    secondary: Color(0xff6e6e73),
    accent: lightAccent,
    divider: Color(0xffdedee3),
    outline: Color(0xff84848b),
  );
  static const dark = (
    background: Color(0xff151518),
    surface: Color(0xff202024),
    inset: Color(0xff1a1a1e),
    elevated: Color(0xff2c2c30),
    highest: Color(0xff343438),
    text: Color(0xfff5f5f7),
    secondary: Color(0xffaeaeb2),
    accent: darkAccent,
    divider: Color(0xff38383e),
    outline: Color(0xff84848c),
  );
  static const amoled = (
    background: Colors.black,
    surface: Color(0xff111113),
    inset: Color(0xff09090b),
    elevated: Color(0xff1e1e21),
    highest: Color(0xff28282c),
    text: Color(0xfff5f5f7),
    secondary: Color(0xffaeaeb2),
    accent: darkAccent,
    divider: Color(0xff2c2c31),
    outline: Color(0xff797980),
  );
  static const mediaScrim = Color(0xc0000000);
}
