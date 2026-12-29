import 'package:flutter/gestures.dart';
import 'package:kumaanime/features/nchat/models/mention.dart';
import 'package:material_ui/material_ui.dart';

enum NChatFormat { bold, italic, underline, strikethrough, monospace, link }

extension NChatFormatMarkers on NChatFormat {
  String get open {
    switch (this) {
      case NChatFormat.bold:
        return '**';
      case NChatFormat.italic:
        return '_';
      case NChatFormat.underline:
        return '__';
      case NChatFormat.strikethrough:
        return '~~';
      case NChatFormat.monospace:
        return '`';
      case NChatFormat.link:
        return '[';
    }
  }

  String get close {
    switch (this) {
      case NChatFormat.link:
        return ']()';
      default:
        return open;
    }
  }
}

class _Rule {
  const _Rule(this.marker, this.apply);
  final String marker;
  final TextStyle Function(TextStyle) apply;
}

final List<_Rule> _rules = [
  _Rule('**', (s) => s.copyWith(fontWeight: FontWeight.w700)),
  _Rule('__', (s) => s.copyWith(decoration: TextDecoration.underline)),
  _Rule('~~', (s) => s.copyWith(decoration: TextDecoration.lineThrough)),
  _Rule('_', (s) => s.copyWith(fontStyle: FontStyle.italic)),
  _Rule('`', (s) => s.copyWith(fontFamily: 'monospace')),
];

final RegExp _linkPattern = RegExp(r'\[([^\]\n]+)\]\(([^)\s]+)\)');

final RegExp _bareUrlPattern = RegExp(
  r'(?:kumaanime|auth\.kumaanime)://[^\s<>"]+'
  r'|https?://[^\s<>"]+'
  r'|\bwww\.[^\s<>"]+'
  r'|(?<![\w@./-])n\.chat/[^\s<>"]+',
  caseSensitive: false,
);

String _trimUrlTail(String url) {
  var out = url;
  while (out.isNotEmpty && '.,;:!?'.contains(out[out.length - 1])) {
    out = out.substring(0, out.length - 1);
  }
  var open = 0;
  for (final c in out.split('')) {
    if (c == '(') open++;
    if (c == ')') open--;
  }
  while (open < 0 && out.endsWith(')')) {
    out = out.substring(0, out.length - 1);
    open++;
  }
  return out;
}

String nchatNormalizeUrl(String url) =>
    url.startsWith('www.') ? 'https://$url' : url;

const int _maxInlineSpanLength = 200;

bool _isWordChar(String? c) {
  if (c == null || c.isEmpty) return false;
  return RegExp(r'[A-Za-z0-9]').hasMatch(c);
}

bool _boundaryOk(String text, String marker, int start, int end) {
  if (marker != '_' && marker != '__') return true;
  final beforeOpen = start == 0 ? null : text[start - 1];
  final afterClose = end + marker.length >= text.length
      ? null
      : text[end + marker.length];
  return !_isWordChar(beforeOpen) && !_isWordChar(afterClose);
}

({int start, int end})? _findValidPair(String text, String marker) {
  var searchFrom = 0;
  while (true) {
    final start = text.indexOf(marker, searchFrom);
    if (start < 0) return null;
    final end = text.indexOf(marker, start + marker.length);
    if (end < 0) return null;
    final inner = text.substring(start + marker.length, end);
    if (!inner.contains('\n') &&
        inner.length <= _maxInlineSpanLength &&
        _boundaryOk(text, marker, start, end)) {
      return (start: start, end: end);
    }
    searchFrom = start + marker.length;
  }
}

List<InlineSpan> nchatFormatSpans(
  String text,
  TextStyle base, {
  Color? linkColor,
  void Function(String url)? onLink,
  Map<String, String> mentions = const {},
  ValueChanged<String>? onMention,
  List<TapGestureRecognizer>? recognizers,
}) {
  if (text.isEmpty) return const [];
  final spans = <InlineSpan>[];
  _walk(text, base, spans, linkColor, onLink, recognizers, mentions, onMention);
  return spans;
}

void _walk(
  String text,
  TextStyle style,
  List<InlineSpan> out,
  Color? linkColor,
  void Function(String url)? onLink,
  List<TapGestureRecognizer>? recognizers,
  Map<String, String> mentions,
  ValueChanged<String>? onMention,
) {
  if (text.isEmpty) return;

  void plain(String value) {
    var cursor = 0;
    if (mentions.isNotEmpty && value.contains('@')) {
      for (final match in MentionToken.pattern.allMatches(value)) {
        var handle = match.group(1)!.toLowerCase();
        while (handle.endsWith('.') && !mentions.containsKey(handle)) {
          handle = handle.substring(0, handle.length - 1);
        }
        final uid = mentions[handle];
        if (uid == null) continue;
        if (cursor < match.start) {
          out.add(
            TextSpan(text: value.substring(cursor, match.start), style: style),
          );
        }
        TapGestureRecognizer? recognizer;
        if (onMention != null) {
          recognizer = TapGestureRecognizer()..onTap = () => onMention(uid);
          recognizers?.add(recognizer);
        }
        cursor = match.start + 1 + handle.length;
        out.add(
          TextSpan(
            text: value.substring(match.start, cursor),
            style: style.copyWith(
              color: linkColor,
              fontWeight: FontWeight.w700,
            ),
            recognizer: recognizer,
          ),
        );
      }
    }
    if (cursor < value.length)
      out.add(TextSpan(text: value.substring(cursor), style: style));
  }

  final link = _linkPattern.firstMatch(text);
  final bare = _bareUrlPattern.firstMatch(text);
  var best = link == null ? -1 : link.start;
  var bestRule = -1;
  var bestEnd = -1;

  for (var i = 0; i < _rules.length; i++) {
    final marker = _rules[i].marker;
    final pair = _findValidPair(text, marker);
    if (pair == null || pair.end == pair.start + marker.length) continue;
    if (best < 0 || pair.start < best) {
      best = pair.start;
      bestRule = i;
      bestEnd = pair.end;
    }
  }

  if (bare != null && (best < 0 || bare.start < best)) {
    final raw = _trimUrlTail(bare.group(0)!);
    if (bare.start > 0) {
      plain(text.substring(0, bare.start));
    }
    TapGestureRecognizer? recognizer;
    if (onLink != null) {
      recognizer = TapGestureRecognizer()
        ..onTap = () => onLink(nchatNormalizeUrl(raw));
      recognizers?.add(recognizer);
    }
    out.add(
      TextSpan(
        text: raw,
        style: style.copyWith(
          color: linkColor ?? style.color,
          decoration: TextDecoration.underline,
        ),
        recognizer: recognizer,
      ),
    );
    _walk(
      text.substring(bare.start + raw.length),
      style,
      out,
      linkColor,
      onLink,
      recognizers,
      mentions,
      onMention,
    );
    return;
  }

  if (best < 0) {
    plain(text);
    return;
  }

  if (best > 0) plain(text.substring(0, best));
  if (bestRule < 0 && link != null && link.start == best) {
    final label = link.group(1)!;
    final url = link.group(2)!;
    TapGestureRecognizer? recognizer;
    if (onLink != null) {
      recognizer = TapGestureRecognizer()..onTap = () => onLink(url);
      recognizers?.add(recognizer);
    }
    out.add(
      TextSpan(
        text: label,
        style: style.copyWith(
          color: linkColor ?? style.color,
          decoration: TextDecoration.underline,
        ),
        recognizer: recognizer,
      ),
    );
    _walk(
      text.substring(link.end),
      style,
      out,
      linkColor,
      onLink,
      recognizers,
      mentions,
      onMention,
    );
    return;
  }

  final rule = _rules[bestRule];
  final inner = text.substring(best + rule.marker.length, bestEnd);
  _walk(
    inner,
    rule.apply(style),
    out,
    linkColor,
    onLink,
    recognizers,
    rule.marker == '`' ? const {} : mentions,
    onMention,
  );
  _walk(
    text.substring(bestEnd + rule.marker.length),
    style,
    out,
    linkColor,
    onLink,
    recognizers,
    mentions,
    onMention,
  );
}

final _previewSpoilers = RegExp(r'\|\|[\s\S]*?(?:\|\||$)');

final RegExp _markerScan = RegExp(r'[*_~`\[]');

final Map<String, String> _stripCache = <String, String>{};

String nchatStripFormatting(String text) {
  if (text.contains('||')) text = text.replaceAll(_previewSpoilers, '•••');
  if (text.isEmpty || !_markerScan.hasMatch(text)) return text;
  final cached = _stripCache[text];
  if (cached != null) return cached;

  var out = text.replaceAllMapped(_linkPattern, (m) => m.group(1)!);
  for (final marker in const ['**', '__', '~~', '_', '`']) {
    var guard = 0;
    while (guard < 20) {
      guard += 1;
      final pair = _findValidPair(out, marker);
      if (pair == null || pair.end == pair.start + marker.length) break;
      final inner = out.substring(pair.start + marker.length, pair.end);
      out =
          out.substring(0, pair.start) +
          inner +
          out.substring(pair.end + marker.length);
    }
  }

  if (_stripCache.length > 300) _stripCache.clear();
  _stripCache[text] = out;
  return out;
}

class NChatRichTextController extends TextEditingController {
  NChatRichTextController({super.text, this.markerColor});

  final Color? markerColor;

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    if (text.isEmpty) return TextSpan(style: base);
    final faded = base.copyWith(
      color:
          markerColor ??
          base.color?.withValues(alpha: 0.35) ??
          const Color(0x59000000),
    );
    final spans = <InlineSpan>[];
    _walkEditable(text, base, faded, spans);
    return TextSpan(style: base, children: spans);
  }
}

void _walkEditable(
  String text,
  TextStyle style,
  TextStyle faded,
  List<InlineSpan> out,
) {
  if (text.isEmpty) return;

  final link = _linkPattern.firstMatch(text);
  var best = link == null ? -1 : link.start;
  var bestRule = -1;
  var bestEnd = -1;

  for (var i = 0; i < _rules.length; i++) {
    final marker = _rules[i].marker;
    final pair = _findValidPair(text, marker);
    if (pair == null || pair.end == pair.start + marker.length) continue;
    if (best < 0 || pair.start < best) {
      best = pair.start;
      bestRule = i;
      bestEnd = pair.end;
    }
  }

  if (best < 0) {
    out.add(TextSpan(text: text, style: style));
    return;
  }

  if (bestRule < 0 && link != null && link.start == best) {
    if (best > 0)
      out.add(TextSpan(text: text.substring(0, best), style: style));
    out.add(TextSpan(text: '[', style: faded));
    out.add(
      TextSpan(
        text: link.group(1)!,
        style: style.copyWith(decoration: TextDecoration.underline),
      ),
    );
    out.add(TextSpan(text: '](${link.group(2)!})', style: faded));
    _walkEditable(text.substring(link.end), style, faded, out);
    return;
  }

  final rule = _rules[bestRule];
  if (best > 0) out.add(TextSpan(text: text.substring(0, best), style: style));
  out.add(TextSpan(text: rule.marker, style: faded));
  final inner = text.substring(best + rule.marker.length, bestEnd);
  _walkEditable(inner, rule.apply(style), faded, out);
  out.add(TextSpan(text: rule.marker, style: faded));
  _walkEditable(
    text.substring(bestEnd + rule.marker.length),
    style,
    faded,
    out,
  );
}

TextEditingValue nchatApplyFormat(TextEditingValue value, NChatFormat format) {
  final selection = value.selection;
  if (!selection.isValid || selection.isCollapsed) return value;
  final text = value.text;
  final picked = selection.textInside(text);
  final before = selection.textBefore(text);
  final after = selection.textAfter(text);

  if (format == NChatFormat.link) {
    final replacement = '[$picked]()';
    return TextEditingValue(
      text: '$before$replacement$after',
      selection: TextSelection.collapsed(
        offset: before.length + replacement.length - 1,
      ),
    );
  }

  final marker = format.open;
  final replacement = '$marker$picked$marker';
  return TextEditingValue(
    text: '$before$replacement$after',
    selection: TextSelection(
      baseOffset: before.length + marker.length,
      extentOffset: before.length + marker.length + picked.length,
    ),
  );
}
