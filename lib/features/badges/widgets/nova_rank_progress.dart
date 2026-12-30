import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../data/badge_registry.dart';
import '../presentation/badge_labels.dart';

String novaRankName(int rank, BadgeLabels labels) {
  if (rank < 0 || rank >= BadgeRegistry.rankIds.length) return labels.rankNumber(rank);
  return BadgeRegistry.instance.byId(BadgeRegistry.rankIds[rank])?.name(labels.locale) ?? labels.rankNumber(rank);
}

class NovaRankProgress extends StatelessWidget {
  const NovaRankProgress({super.key, required this.xp, required this.rank, required this.thresholds});

  final int xp;
  final int rank;
  final List<int> thresholds;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final style = context.appColors.typography.caption;
    if (thresholds.isEmpty) return Text('${labels.number(xp)} XP', style: style);
    final index = rank.clamp(0, thresholds.length - 1);
    final last = index == thresholds.length - 1;
    final start = thresholds[index];
    final next = last ? start : thresholds[index + 1];
    final message = last ? labels.maximum : labels.nextRank((next - xp).clamp(0, next), novaRankName(index + 1, labels));
    return Semantics(
      label: message,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FluentProgressBar(
            height: AppSpacing.itemTight,
            value: next <= start ? 1 : ((xp - start) / (next - start)).clamp(0, 1),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(message, style: style),
        ],
      ),
    );
  }
}
