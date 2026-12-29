import 'package:material_ui/material_ui.dart';

class NChatAccentThemeInfo {
  const NChatAccentThemeInfo({
    required this.id,
    required this.light,
    required this.dark,
  });

  final String id;
  final Color light;
  final Color dark;
}

const List<String> nchatAccentThemeIds = [
  'teal',
  'blue',
  'purple',
  'rose',
  'amber',
];

const Map<String, NChatAccentThemeInfo> nchatAccentThemes = {
  'teal': NChatAccentThemeInfo(
    id: 'teal',
    light: Color(0xff216760),
    dark: Color(0xff86d3c5),
  ),
  'blue': NChatAccentThemeInfo(
    id: 'blue',
    light: Color(0xff275b98),
    dark: Color(0xffa2cdff),
  ),
  'purple': NChatAccentThemeInfo(
    id: 'purple',
    light: Color(0xff6845ac),
    dark: Color(0xffc9baff),
  ),
  'rose': NChatAccentThemeInfo(
    id: 'rose',
    light: Color(0xff953850),
    dark: Color(0xffedabba),
  ),
  'amber': NChatAccentThemeInfo(
    id: 'amber',
    light: Color(0xff804e0b),
    dark: Color(0xffedc783),
  ),
};
