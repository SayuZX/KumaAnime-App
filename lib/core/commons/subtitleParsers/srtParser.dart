import 'package:kumaanime/core/commons/subtitleParsers/util.dart';
import 'package:kumaanime/ui/models/widgets/subtitles/subtitle.dart';

class SrtRipper {
  static final _alignTag = RegExp(r'\{\\an(\d+)\}');
  static final _anyHtmlTag = RegExp(r'</?[a-zA-Z][^>]*>');
  static final _assTag = RegExp(r'\{[^}]*\}');
  static final _italicTag = RegExp(r'<\s*i\s*[^>]*>', caseSensitive: false);
  static final _boldTag = RegExp(r'<\s*b\s*[^>]*>', caseSensitive: false);
  static final _underlineTag = RegExp(r'<\s*u\s*[^>]*>', caseSensitive: false);
  static final _fontColor = RegExp(
      r'''<\s*font[^>]*\bcolor\s*=\s*["']?\s*(#?[0-9a-zA-Z]+)''',
      caseSensitive: false);

  List<Subtitle> parseSrt(String rawSource) {
    final List<Subtitle> subs = [];
    final sections = rawSource.split(RegExp(r"\r\n\r\n|\n\n|\r\r"));
    for (final section in sections) {
      final lines = section.split(RegExp(r"\n|\r\n|\r"));
      if (lines.isEmpty) continue;
      if (lines.length < 3) continue; // there should atleast be 2 lines bru
      final timestamps = lines[1];
      final tsSplit = timestamps.split("-->");
      if (tsSplit.length < 2) continue;
      final Duration start;
      final Duration end;
      try {
        start = _parseTimestamp(tsSplit[0]);
        end = _parseTimestamp(tsSplit[1]);
      } catch (_) {
        continue;
      }

      String text = lines.sublist(2).join('\n').trim();

      SubtitleAlignment alignment = SubtitleAlignment.bottomCenter;
      final alignMatch = _alignTag.firstMatch(text);
      if (alignMatch != null) {
        final n = int.tryParse(alignMatch.group(1)!);
        if (n != null && n >= 1 && n <= 9) {
          alignment = SubtitleParserUtil.getAlignmentFromNumber(n);
        }
      }

      final style = _styleOf(text);

      // Strip every markup tag wherever it sits, not just at the start of the
      // cue, so things like <font color="#ffff00"> never reach the screen.
      text = text
          .replaceAll(_anyHtmlTag, '')
          .replaceAll(_assTag, '')
          .replaceAll('&nbsp;', ' ')
          .replaceAll('&amp;', '&')
          .replaceAll('&lt;', '<')
          .replaceAll('&gt;', '>')
          .replaceAll('&quot;', '"')
          .replaceAll('&#39;', "'")
          .trim();

      if (text.isEmpty) continue;

      subs.add(Subtitle(
        dialogue: text,
        end: end,
        start: start,
        alignment: alignment,
        style: style,
      ));
    }
    return subs;
  }

  SubtitleStyle? _styleOf(String raw) {
    final italic = _italicTag.hasMatch(raw);
    final bold = _boldTag.hasMatch(raw);
    final underline = _underlineTag.hasMatch(raw);
    final color = _parseHtmlColor(_fontColor.firstMatch(raw)?.group(1));

    if (!italic && !bold && !underline && color == null) return null;
    return SubtitleStyle(
      italic: italic ? true : null,
      bold: bold ? true : null,
      underline: underline ? true : null,
      primaryColor: color,
    );
  }

  static const _namedColors = <String, int>{
    'white': 0xFFFFFFFF,
    'black': 0xFF000000,
    'red': 0xFFFF0000,
    'lime': 0xFF00FF00,
    'green': 0xFF008000,
    'blue': 0xFF0000FF,
    'yellow': 0xFFFFFF00,
    'cyan': 0xFF00FFFF,
    'aqua': 0xFF00FFFF,
    'magenta': 0xFFFF00FF,
    'fuchsia': 0xFFFF00FF,
    'silver': 0xFFC0C0C0,
    'gray': 0xFF808080,
    'grey': 0xFF808080,
    'maroon': 0xFF800000,
    'olive': 0xFF808000,
    'navy': 0xFF000080,
    'purple': 0xFF800080,
    'teal': 0xFF008080,
    'orange': 0xFFFFA500,
  };

  int? _parseHtmlColor(String? raw) {
    if (raw == null) return null;
    final value = raw.trim();
    if (value.isEmpty) return null;

    if (!value.startsWith('#')) {
      return _namedColors[value.toLowerCase()];
    }

    var hex = value.substring(1);
    if (hex.length == 3) {
      hex = hex.split('').map((c) => '$c$c').join();
    }
    if (hex.length == 6) hex = 'FF$hex';
    if (hex.length != 8) return null;
    return int.tryParse(hex, radix: 16);
  }

  Duration _parseTimestamp(String timestamp) {
    final hr_m_s = timestamp.trim().split(":");
    final s_ms = hr_m_s[2].split(RegExp(r'[,.]'));
    final msRaw = s_ms.length > 1 ? s_ms[1] : '0';
    final ms = msRaw.length >= 3
        ? msRaw.substring(0, 3)
        : msRaw.padRight(3, '0');
    return Duration(
        hours: int.parse(hr_m_s[0]),
        minutes: int.parse(hr_m_s[1]),
        seconds: int.parse(s_ms[0]),
        milliseconds: int.parse(ms));
  }
}
