import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/animations/badge_reveal.dart';
import 'package:kumaanime/features/badges/domain/badge_models.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:kumaanime/features/badges/widgets/nova_badge.dart';
import 'package:material_ui/material_ui.dart';

import '../models/seasonal_calendar.dart';
import 'event_badge_card.dart';

/// Resolve the name and rarity from the receipt, not the viewer's inventory.
class EventBadgePreview extends StatelessWidget {
  const EventBadgePreview({super.key, required this.entry});

  final BadgeEntry entry;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    return BadgeReveal(
      key: ValueKey(entry.id),
      id: entry.id,
      rarity: entry.rarity,
      motion: BadgeMotion.preview,
      child: Semantics(
        image: true,
        excludeSemantics: true,
        label: labels.badgeName(entry.name(labels.locale)),
        child: NovaBadge(id: entry.id, size: 120),
      ),
    );
  }
}

class EventBadgeDates extends StatelessWidget {
  const EventBadgeDates({
    super.key,
    required this.entry,
    required this.occasions,
    required this.today,
  });

  final BadgeEntry entry;
  final List<SeasonalOccasion> occasions;
  final String today;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final type = context.appColors.typography;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(labels.eventDates, style: type.subtitle),
        for (final event in occasions) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(event.name(labels.locale), style: type.body),
          Text(
            [
              labels.eventDate(event.date),
              EventBadgeStatus.forEntry(
                entry,
                today,
                occasion: event.date,
              ).label(labels),
            ].join(' · '),
            style: type.bodySub,
          ),
        ],
      ],
    );
  }
}
