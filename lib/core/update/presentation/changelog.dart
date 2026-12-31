part of 'update_center.dart';

final _paragraph = RegExp(r'\r?\n(?:[ \t]*\r?\n)+');
final _bullet = RegExp(r'^[-*•]\s+');
final _heading = RegExp(r'^#{1,6}\s+');

String _firstTopic(String notes) {
  final end = notes.indexOf(_paragraph);
  return end < 0 ? notes : notes.substring(0, end).trimRight();
}

Iterable<Widget> _topicCards(String notes) sync* {
  if (notes.trim().isEmpty) return;
  for (final block in notes.split(_paragraph)) {
    final text = block.trim();
    if (text.isNotEmpty) yield _TopicCard(text);
  }
}

class _TopicCard extends StatelessWidget {
  const _TopicCard(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = colors.typography;
    final lines = const LineSplitter().convert(text);
    final list = lines.length > 1 &&
        !_bullet.hasMatch(lines.first) &&
        lines.skip(1).every(_bullet.hasMatch);
    return AppCard(
      padding: AppSpacing.cardInsets,
      margin: const EdgeInsets.only(bottom: AppSpacing.md),
      child: !list
          ? Text(text, style: type.body)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpacing.sm,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    lines.first.replaceFirst(_heading, ''),
                    style: type.bodyStrong.copyWith(color: colors.accent),
                  ),
                ),
                for (final line in lines.skip(1))
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpacing.sm,
                    children: [
                      ExcludeSemantics(child: Text('•', style: type.bodySub)),
                      Expanded(
                        child: Text(line.replaceFirst(_bullet, ''), style: type.body),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}
