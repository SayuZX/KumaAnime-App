import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/social/userFields.dart';

class UsernameEffect {
  final int? color;
  final String effectType;
  final String font;

  const UsernameEffect({
    this.color,
    this.effectType = UserDefaults.effectTypeNone,
    this.font = UserDefaults.fontDefault,
  });

  bool get isEmpty =>
      color == null &&
      (effectType.isEmpty || effectType == UserDefaults.effectTypeNone) &&
      (font.isEmpty || font == UserDefaults.fontDefault);

  Color? get colorValue => color == null ? null : Color(color!);

  factory UsernameEffect.fromMap(Map<dynamic, dynamic>? map) {
    if (map == null || map.isEmpty) return const UsernameEffect();
    return UsernameEffect(
      color: UserRead.colorValue(map, UserFields.effectColor),
      effectType: UserRead.str(
        map,
        UserFields.effectType,
        UserDefaults.effectTypeNone,
      ),
      font: UserRead.str(map, UserFields.effectFont, UserDefaults.fontDefault),
    );
  }

  Map<String, dynamic> toMap() => {
        UserFields.effectColor: color,
        UserFields.effectType: effectType,
        UserFields.effectFont: font,
      };

  UsernameEffect copyWith({
    int? color,
    bool clearColor = false,
    String? effectType,
    String? font,
  }) {
    return UsernameEffect(
      color: clearColor ? null : (color ?? this.color),
      effectType: effectType ?? this.effectType,
      font: font ?? this.font,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UsernameEffect &&
      other.color == color &&
      other.effectType == effectType &&
      other.font == font;

  @override
  int get hashCode => Object.hash(color, effectType, font);
}
