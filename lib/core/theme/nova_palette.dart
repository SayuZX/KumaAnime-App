import 'package:material_ui/material_ui.dart';

/// Source colors. The theme resolves readable ink against the actual surfaces,
/// including custom accents and the user's system palette.
abstract final class NovaPalette {
  static const ribbon = Color(0xff5968d9);
  static const lightAccent = Color(0xff5058b7);
  static const darkAccent = Color(0xffaeb6f5);
  static const light = (
    background: Color(0xfff5f5f7),
    surface: Color(0xffffffff),
    inset: Color(0xffeceef4),
    elevated: Color(0xfffafbff),
    highest: Color(0xffe5e8f1),
    text: Color(0xff1b1d28),
    secondary: Color(0xff515568),
    accent: lightAccent,
    divider: Color(0xffdce0eb),
    outline: Color(0xff797e8e),
  );
  static const dark = (
    background: Color(0xff151518),
    surface: Color(0xff21232e),
    inset: Color(0xff1c1e27),
    elevated: Color(0xff292c39),
    highest: Color(0xff333745),
    text: Color(0xfff3f4fa),
    secondary: Color(0xffc0c3d1),
    accent: darkAccent,
    divider: Color(0xff393d4b),
    outline: Color(0xff8b8e9f),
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
