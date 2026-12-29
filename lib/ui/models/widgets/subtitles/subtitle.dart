class SubtitleStyle {
  final String? fontFamily;
  final double? fontSize;
  final int? primaryColor;
  final int? outlineColor;
  final int? backColor;
  final bool? bold;
  final bool? italic;
  final bool? underline;
  final double? outlineWidth;
  final double? shadowDepth;

  const SubtitleStyle({
    this.fontFamily,
    this.fontSize,
    this.primaryColor,
    this.outlineColor,
    this.backColor,
    this.bold,
    this.italic,
    this.underline,
    this.outlineWidth,
    this.shadowDepth,
  });

  bool get isEmpty =>
      fontFamily == null &&
      fontSize == null &&
      primaryColor == null &&
      outlineColor == null &&
      backColor == null &&
      bold == null &&
      italic == null &&
      underline == null &&
      outlineWidth == null &&
      shadowDepth == null;

  SubtitleStyle merge(SubtitleStyle? other) {
    if (other == null) return this;
    return SubtitleStyle(
      fontFamily: other.fontFamily ?? fontFamily,
      fontSize: other.fontSize ?? fontSize,
      primaryColor: other.primaryColor ?? primaryColor,
      outlineColor: other.outlineColor ?? outlineColor,
      backColor: other.backColor ?? backColor,
      bold: other.bold ?? bold,
      italic: other.italic ?? italic,
      underline: other.underline ?? underline,
      outlineWidth: other.outlineWidth ?? outlineWidth,
      shadowDepth: other.shadowDepth ?? shadowDepth,
    );
  }

  @override
  String toString() =>
      'SubtitleStyle(font: $fontFamily, size: $fontSize, primary: $primaryColor, outline: $outlineColor, bold: $bold, italic: $italic)';
}

class Subtitle {
  final Duration start;
  final Duration end;
  final String dialogue;
  final SubtitleAlignment alignment;
  final SubtitleStyle? style;

  Subtitle(
      {required this.dialogue,
      required this.end,
      required this.start,
      this.alignment = SubtitleAlignment.bottomCenter, // maybe later!
      this.style});

  @override
  String toString() => 'Subtitle(start: $start, end: $end, dialogue: $dialogue, alignment: $alignment, style: $style)';
}

// numbers for numpad type alignment in srt/ass
enum SubtitleAlignment {
  bottomLeft, // 1
  bottomCenter, // 2
  bottomRight, // 3
  centerLeft, // 4
  center, // 5
  centerRight, // 6
  topLeft, // 7
  topCenter, // 8
  topRight, // 9
}
