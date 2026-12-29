// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'package:kumaanime/core/commons/extensions.dart';

class SubtitleSettings {
  final Color textColor;
  final Color strokeColor;
  final Color backgroundColor;

  final String? fontFamily;

  final double strokeWidth;
  final double fontSize;
  final double bottomMargin;
  final double backgroundTransparency;

  final bool bold;
  final bool enableShadows;

  final double opacity;
  final double offset; // in seconds
  final String defaultLanguage;

  /// Honour the font/colour/weight embedded in the subtitle file (ASS styles)
  /// instead of forcing the app-wide look.
  final bool useEmbeddedStyles;

  const SubtitleSettings({
    this.backgroundColor = Colors.black,
    this.backgroundTransparency = 0,
    this.bottomMargin = 30,
    this.fontSize = 24,
    this.strokeColor = Colors.black,
    this.strokeWidth = 2,
    this.textColor = Colors.white,
    this.fontFamily = "Rubik",
    this.bold = false,
    this.enableShadows = true,
    this.opacity = 1.0,
    this.offset = 0.0,
    this.defaultLanguage = "Indonesia",
    this.useEmbeddedStyles = true,
  });

  SubtitleSettings copyWith({
    Color? textColor,
    Color? strokeColor,
    Color? backgroundColor,
    String? fontFamily,
    double? strokeWidth,
    double? fontSize,
    double? bottomMargin,
    double? backgroundTransparency,
    bool? bold,
    bool? enableShadows,
    double? opacity,
    double? offset,
    String? defaultLanguage,
    bool? useEmbeddedStyles,
  }) {
    return SubtitleSettings(
      textColor: textColor ?? this.textColor,
      strokeColor: strokeColor ?? this.strokeColor,
      backgroundColor: backgroundColor ?? this.backgroundColor,
      fontFamily: fontFamily ?? this.fontFamily,
      strokeWidth: strokeWidth ?? this.strokeWidth,
      fontSize: fontSize ?? this.fontSize,
      bottomMargin: bottomMargin ?? this.bottomMargin,
      backgroundTransparency: backgroundTransparency ?? this.backgroundTransparency,
      bold: bold ?? this.bold,
      enableShadows: enableShadows ?? this.enableShadows,
      opacity: opacity ?? this.opacity,
      offset: offset ?? this.offset,
      defaultLanguage: defaultLanguage ?? this.defaultLanguage,
      useEmbeddedStyles: useEmbeddedStyles ?? this.useEmbeddedStyles,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'textColor': textColor.toInt(),
      'strokeColor': strokeColor.toInt(),
      'backgroundColor': backgroundColor.toInt(),
      'fontFamily': fontFamily,
      'strokeWidth': strokeWidth,
      'fontSize': fontSize,
      'bottomMargin': bottomMargin,
      'backgroundTransparency': backgroundTransparency,
      'bold': bold,
      'enableShadows': enableShadows,
      'opacity': opacity,
      'offset': offset,
      'defaultLanguage': defaultLanguage,
      'useEmbeddedStyles': useEmbeddedStyles,
    };
  }

  factory SubtitleSettings.fromMap(Map<dynamic, dynamic> map) {
    return SubtitleSettings(
      textColor: Color(map['textColor'] as int? ?? Colors.white.toInt()),
      strokeColor: Color(map['strokeColor'] as int? ?? Colors.black.toInt()),
      backgroundColor: Color((map['backgroundColor'] ?? Colors.black.toInt()) as int),
      fontFamily: map['fontFamily'] as String? ?? 'Rubik',
      strokeWidth: (map['strokeWidth'] as num?)?.toDouble() ?? 1.1,
      fontSize: (map['fontSize'] as num?)?.toDouble() ?? 24,
      bottomMargin: (map['bottomMargin'] as num?)?.toDouble() ?? 30,
      backgroundTransparency: (map['backgroundTransparency'] as num?)?.toDouble() ?? 0,
      bold: (map['bold'] ?? false) as bool,
      enableShadows: (map['enableShadows'] ?? true) as bool,
      opacity: (map['opacity'] as num?)?.toDouble() ?? 1,
      offset: (map['offset'] as num?)?.toDouble() ?? 0,
      defaultLanguage: (map['defaultLanguage'] ?? "Indonesia") as String,
      useEmbeddedStyles: (map['useEmbeddedStyles'] ?? true) as bool,
    );
  }

  String toJson() => json.encode(toMap());

  factory SubtitleSettings.fromJson(String source) =>
      SubtitleSettings.fromMap(json.decode(source) as Map<String, dynamic>);

  @override
  String toString() {
    return 'SubtitleSettings(textColor: $textColor, strokeColor: $strokeColor, backgroundColor: $backgroundColor, fontFamily: $fontFamily, strokeWidth: $strokeWidth, fontSize: $fontSize, bottomMargin: $bottomMargin, backgroundTransparency: $backgroundTransparency, bold: $bold, enableShadows: $enableShadows, opacity: $opacity, offset: $offset, defaultLanguage: $defaultLanguage)';
  }
}
