import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';

import '../models/search.dart';

class HomeHighlight extends StatelessWidget {
  const HomeHighlight(
    this.text, {
    super.key,
    this.term = '',
    required this.style,
    this.lines = 1,
  });
  final String text;
  final String term;
  final TextStyle style;
  final int lines;

  @override
  Widget build(BuildContext context) {
    if (term.isEmpty)
      return Text(
        text,
        style: style,
        maxLines: lines,
        overflow: TextOverflow.ellipsis,
      );
    final value = searchSnippet(text, term);
    final match = TextStyle(
      color: context.appColors.text,
      backgroundColor: context.appColors.accentSoft,
      fontWeight: FontWeight.w700,
    );
    final spans = <TextSpan>[];
    var start = 0;
    for (final hit in RegExp(
      RegExp.escape(term),
      caseSensitive: false,
      unicode: true,
    ).allMatches(value).take(12)) {
      if (hit.start > start)
        spans.add(TextSpan(text: value.substring(start, hit.start)));
      spans.add(TextSpan(text: hit.group(0), style: match));
      start = hit.end;
    }
    spans.add(TextSpan(text: value.substring(start)));
    return Text.rich(
      TextSpan(children: spans),
      style: style,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
