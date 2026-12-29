import 'package:kumaanime/core/commons/subtitleParsers/subtitleParsers.dart';
import 'package:kumaanime/core/commons/subtitleParsers/util.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';

// Vibecoded parser dont blame me for this mess
class ASSRIPPER {
  // Cache field order from Format line: field name -> index
  Map<String, int>? _fieldOrder;

  // Styles declared in [V4+ Styles]: style name (lowercased) -> style
  final Map<String, SubtitleStyle> _styles = {};

  List<Subtitle> parseASS(String rawAss) {
    final subtitles = <Subtitle>[];
    final lines = rawAss.split('\n');

    _fieldOrder = null;
    _styles.clear();

    // Parse the Format line of [Events] plus every Style: row of [V4+ Styles]
    var inEventsSection = false;
    var inStylesSection = false;
    Map<String, int>? styleOrder;
    for (var line in lines) {
      final trimmed = line.trim();

      if (trimmed.startsWith('[')) {
        final head = trimmed.toLowerCase();
        inEventsSection = head.contains('events');
        inStylesSection = head.contains('styles');
        continue;
      }

      if (inStylesSection) {
        if (trimmed.startsWith('Format:')) {
          styleOrder = _parseFormatLine(line);
        } else if (trimmed.startsWith('Style:')) {
          _registerStyle(trimmed, styleOrder);
        }
      }

      // parse the event format; keep scanning so a [V4+ Styles] block that
      // comes after [Events] is still picked up
      if (inEventsSection && trimmed.startsWith('Format:')) {
        _fieldOrder ??= _parseFormatLine(line);
      }
    }

    final eventLines = lines.where((line) => line.startsWith('Dialogue:'));
    for (var eventLine in eventLines) {
      try {
        final parsed = _parseASSEventLine(eventLine);
        subtitles.add(parsed);
      } catch (_) {
        // Skip malformed dialogue lines gracefully
        continue;
      }
    }
    return subtitles;
  }

  void _registerStyle(String line, Map<String, int>? order) {
    final content = line.substring(line.indexOf(':') + 1);
    final parts = content.split(',');
    if (parts.isEmpty) return;

    String? at(String field, int fallback) {
      final idx = order?[field] ?? fallback;
      if (idx < 0 || idx >= parts.length) return null;
      final v = parts[idx].trim();
      return v.isEmpty ? null : v;
    }

    final name = at('Name', 0);
    if (name == null) return;

    _styles[name.toLowerCase()] = SubtitleStyle(
      fontFamily: _normalizeFontName(at('Fontname', 1)),
      fontSize: double.tryParse(at('Fontsize', 2) ?? ''),
      primaryColor: _parseAssColor(at('PrimaryColour', 3)),
      outlineColor: _parseAssColor(at('OutlineColour', 5)),
      backColor: _parseAssColor(at('BackColour', 6)),
      bold: _parseAssBool(at('Bold', 7)),
      italic: _parseAssBool(at('Italic', 8)),
      underline: _parseAssBool(at('Underline', 9)),
      outlineWidth: double.tryParse(at('Outline', 16) ?? ''),
      shadowDepth: double.tryParse(at('Shadow', 17) ?? ''),
    );
  }

  // ASS fontnames may carry an @ prefix (vertical layout variants)
  String? _normalizeFontName(String? raw) {
    if (raw == null) return null;
    final name = raw.replaceFirst(RegExp(r'^@'), '').trim();
    return name.isEmpty ? null : name;
  }

  bool? _parseAssBool(String? raw) {
    if (raw == null) return null;
    final v = int.tryParse(raw);
    if (v == null) return null;
    // ASS uses -1 for true and 0 for false
    return v != 0;
  }

  // ASS colours are &HAABBGGRR (alpha is inverted: 00 = opaque)
  int? _parseAssColor(String? raw) {
    if (raw == null) return null;
    var hex = raw.trim().replaceAll(RegExp(r'^&[hH]'), '').replaceAll('&', '');
    if (hex.isEmpty) return null;
    if (hex.length > 8) hex = hex.substring(hex.length - 8);
    final value = int.tryParse(hex, radix: 16);
    if (value == null) return null;

    final hasAlpha = hex.length > 6;
    final aa = hasAlpha ? (value >> 24) & 0xFF : 0x00;
    final bb = (value >> 16) & 0xFF;
    final gg = (value >> 8) & 0xFF;
    final rr = value & 0xFF;
    final alpha = 0xFF - aa;
    return (alpha << 24) | (rr << 16) | (gg << 8) | bb;
  }

  // Inline {\...} overrides that apply to the whole line
  SubtitleStyle? _inlineStyle(String rawText) {
    final blocks = RegExp(r'\{([^}]*)\}').allMatches(rawText);
    if (blocks.isEmpty) return null;

    String? font;
    double? size;
    int? primary;
    int? outline;
    bool? bold;
    bool? italic;
    bool? underline;

    for (final block in blocks) {
      final body = block.group(1) ?? '';
      final fn = RegExp(r'\\fn([^\\}]+)').firstMatch(body)?.group(1);
      if (fn != null) font = _normalizeFontName(fn);
      final fs = RegExp(r'\\fs(\d+(?:\.\d+)?)').firstMatch(body)?.group(1);
      if (fs != null) size = double.tryParse(fs);
      final c1 = RegExp(r'\\(?:1c|c)&[hH]([0-9a-fA-F]{1,8})&?')
          .firstMatch(body)
          ?.group(1);
      if (c1 != null) primary = _parseAssColor(c1);
      final c3 = RegExp(r'\\3c&[hH]([0-9a-fA-F]{1,8})&?')
          .firstMatch(body)
          ?.group(1);
      if (c3 != null) outline = _parseAssColor(c3);
      final b = RegExp(r'\\b([01])(?![0-9])').firstMatch(body)?.group(1);
      if (b != null) bold = b == '1';
      final i = RegExp(r'\\i([01])(?![0-9])').firstMatch(body)?.group(1);
      if (i != null) italic = i == '1';
      final u = RegExp(r'\\u([01])(?![0-9])').firstMatch(body)?.group(1);
      if (u != null) underline = u == '1';
    }

    final style = SubtitleStyle(
      fontFamily: font,
      fontSize: size,
      primaryColor: primary,
      outlineColor: outline,
      bold: bold,
      italic: italic,
      underline: underline,
    );
    return style.isEmpty ? null : style;
  }

  Map<String, int> _parseFormatLine(String line) {
    // Extract field names after "Format:"
    final content = line.substring(line.indexOf(':') + 1).trim();
    final fieldNames = content.split(',').map((f) => f.trim()).toList();
    final order = <String, int>{};
    for (var i = 0; i < fieldNames.length; i++) {
      order[fieldNames[i]] = i;
    }
    return order;
  }

  static final _htmlTag = RegExp(
    r'</?(?:i|b|u|s|font|span|strong|em|br)(?:\s[^>]*)?/?>',
    caseSensitive: false,
  );

  String _removeASSFormatting(String text) {
    return text
        .replaceAll(RegExp(r'\{[^}]*\\p[1-9]\d*[^}]*\}[^{]*'), '')
        .replaceAll(RegExp(r'\{[^}]*\}'), '')
        // some releases mix HTML markup into ASS dialogue
        .replaceAll(_htmlTag, '');
  }

  SubtitleAlignment _getAlignmentFromStyleName(String styleName) {
    // Check for common alignment keywords in style names
    if (styleName.contains('topcenter') || styleName.contains('top_center')) {
      return SubtitleAlignment.topCenter;
    } else if (styleName.contains('topleft') ||
        styleName.contains('top_left')) {
      return SubtitleAlignment.topLeft;
    } else if (styleName.contains('topright') ||
        styleName.contains('top_right')) {
      return SubtitleAlignment.topRight;
    } else if (styleName.contains('bottomcenter') ||
        styleName.contains('bottom_center')) {
      return SubtitleAlignment.bottomCenter;
    } else if (styleName.contains('bottomleft') ||
        styleName.contains('bottom_left')) {
      return SubtitleAlignment.bottomLeft;
    } else if (styleName.contains('bottomright') ||
        styleName.contains('bottom_right')) {
      return SubtitleAlignment.bottomRight;
    } else if (styleName.contains('centerleft') ||
        styleName.contains('center_left') ||
        styleName.contains('middleleft')) {
      return SubtitleAlignment.centerLeft;
    } else if (styleName.contains('centerright') ||
        styleName.contains('center_right') ||
        styleName.contains('middleright')) {
      return SubtitleAlignment.centerRight;
    } else if (styleName == 'center' || styleName.contains('middle')) {
      return SubtitleAlignment.center;
    }
    // Default to bottom center if no match
    return SubtitleAlignment.bottomCenter;
  }

  Subtitle _parseASSEventLine(String line) {
    int fieldCount = 10; // maximum params

    if (_fieldOrder != null && _fieldOrder!.isNotEmpty) {
      fieldCount = _fieldOrder!.length;
    }

    // Remove the leading "Dialogue:" and parse the 9 fixed fields, leaving the rest as text
    final content = line.substring('Dialogue:'.length).trim();
    final fields = <String>[];
    var startIdx = 0;
    for (var i = 0; i < fieldCount - 1; i++) {
      final next = content.indexOf(',', startIdx);
      if (next == -1) {
        // Malformed line; fall back to naive parsing
        break;
      }
      fields.add(content.substring(startIdx, next));
      startIdx = next + 1;
    }
    // Remaining content is the dialogue/text (may contain commas)
    final rawText = startIdx < content.length
        ? content.substring(startIdx)
        : '';

    if (fields.length < 3) {
      throw FormatException('Malformed ASS Dialogue line: not enough fields');
    }

    // Determine field positions from Format line or use standard positions
    startIdx = _fieldOrder?['Start'] ?? 1;
    final endIdx = _fieldOrder?['End'] ?? 2;

    if (fields.length <= startIdx || fields.length <= endIdx) {
      throw FormatException('Malformed ASS Dialogue line: missing time fields');
    }

    // Parse times from determined positions
    Duration start = Duration.zero;
    Duration end = Duration.zero;
    start = Subtitleparsers.parseDuration(fields[startIdx].trim());
    end = Subtitleparsers.parseDuration(fields[endIdx].trim());

    // Try to get base alignment from Style field name
    SubtitleAlignment alignment = SubtitleAlignment.bottomCenter;
    SubtitleStyle? style;
    final styleIdx = _fieldOrder?['Style'] ?? 3;
    if (fields.length > styleIdx) {
      final styleName = fields[styleIdx].trim().toLowerCase();
      alignment = _getAlignmentFromStyleName(styleName);
      style = _styles[styleName] ?? _styles['default'];
    }
    style ??= _styles['default'];

    // Inline {\...} overrides win over the named style
    final inline = _inlineStyle(rawText);
    if (inline != null) {
      style = style == null ? inline : style.merge(inline);
    }

    // Detect alignment override tags anywhere in the text: {\anN}
    final alignPattern = RegExp(r'\{\\an(\d+)\}');
    final alignMatches = alignPattern.allMatches(rawText);
    if (alignMatches.isNotEmpty) {
      // Use the last alignment specified (inline tags override style)
      final lastMatch = alignMatches.last;
      final alignmentNumber = int.parse(lastMatch.group(1)!);
      alignment = SubtitleParserUtil.getAlignmentFromNumber(alignmentNumber);
    }

    // Clean formatting tags from dialogue and normalize explicit ASS newline markers
    final dialogue = _removeASSFormatting(rawText)
        .replaceAll(r"\N", "\n")
        .replaceAll(r"\n", "\n")
        .replaceAll(r"\h", " ")
        .trim();

    return Subtitle(
      dialogue: dialogue,
      end: end,
      start: start,
      alignment: alignment,
      style: style,
    );
  }
}
