import 'dart:math' as math;

import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/widgets/event_badge_card.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/badge_models.dart';
import 'nova_badge_card.dart';

/// A lazy sliver for a collection with scrolling search and filter controls.
class NovaBadgeGrid extends StatelessWidget {
  const NovaBadgeGrid({
    super.key,
    required this.entries,
    required this.equipped,
    required this.onSelect,
    required this.today,
  });

  final List<BadgeEntry> entries;
  final List<String> equipped;
  final ValueChanged<BadgeEntry> onSelect;
  final String today;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context);
    final minimumWidth = 54 + scale.scale(14) * 3.6;
    final height = 90 + scale.scale(14) * 2.85 + scale.scale(12) * 2.85;
    return SliverLayoutBuilder(
      builder: (context, constraints) => SliverGrid.builder(
        itemCount: entries.length,
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: math.max(1, ((constraints.crossAxisExtent + AppSpacing.sm) / (minimumWidth + AppSpacing.sm)).floor()),
          mainAxisExtent: height,
          crossAxisSpacing: AppSpacing.sm,
          mainAxisSpacing: AppSpacing.sm,
        ),
        itemBuilder: (context, index) {
          final entry = entries[index];
          if (entry.group == 'event') {
            return EventBadgeCard(
              key: ValueKey(entry.id),
              entry: entry,
              today: today,
              equipped: equipped.contains(entry.id),
              onTap: () => onSelect(entry),
            );
          }
          return NovaBadgeCard(
            key: ValueKey(entry.id),
            entry: entry,
            equipped: equipped.contains(entry.id),
            onTap: () => onSelect(entry),
          );
        },
      ),
    );
  }
}
