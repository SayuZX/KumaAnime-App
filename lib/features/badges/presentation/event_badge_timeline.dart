import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/models/seasonal_calendar.dart';
import 'package:kumaanime/features/seasonal/widgets/event_badge_card.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/badge_models.dart';
import '../widgets/nova_badge.dart';
import 'badge_labels.dart';

class EventBadgeTimeline extends StatelessWidget {
  const EventBadgeTimeline({
    super.key,
    required this.history,
    required this.today,
    required this.calendar,
    required this.entries,
    required this.onSelect,
  });

  final bool history;
  final String today;
  final SeasonalCalendar calendar;
  final List<BadgeEntry> entries;
  final ValueChanged<BadgeEntry> onSelect;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final designs = {for (final entry in entries) entry.id: entry};
    final rows = <({String date, String name, BadgeEntry entry})>[];
    for (final event in calendar.events) {
      final entry = designs[event.id];
      if (entry == null) continue;
      final earned = entry.owned && entry.eventId == event.date;
      if (history != (earned || event.date.compareTo(today) < 0)) continue;
      rows.add((
        date: event.date,
        name: earned ? entry.name(labels.locale) : event.name(labels.locale),
        entry: entry,
      ));
    }
    if (history) {
      // A later calendar can replace a date without invalidating its receipt.
      for (final entry in entries) {
        final date = entry.eventId;
        if (!entry.owned ||
            date == null ||
            calendar.forBadge(entry.id).any((e) => e.date == date))
          continue;
        rows.add((date: date, name: entry.name(labels.locale), entry: entry));
      }
      rows.sort((a, b) => b.date.compareTo(a.date));
    }
    if (rows.isEmpty) {
      return SliverToBoxAdapter(
        child: NovaFeedback(
          icon: history ? AppIcons.workHistory : AppIcons.calendar03,
          message: history ? labels.noPastEvents : labels.noUpcomingEvents,
        ),
      );
    }
    final colors = context.appColors;
    final type = colors.typography;
    return SliverList.separated(
      itemCount: rows.length,
      separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
      itemBuilder: (context, index) {
        final row = rows[index];
        final entry = row.entry;
        final status = EventBadgeStatus.forEntry(
          entry,
          today,
          occasion: row.date,
        );
        final summary = [
          labels.eventDate(row.date),
          status.label(labels),
          if (entry.owned && status != EventBadgeStatus.unlocked)
            labels.designCollected,
        ].join(' · ');
        return Semantics(
          button: true,
          label: '${row.name}, $summary',
          onTap: () => onSelect(entry),
          excludeSemantics: true,
          child: AppCard(
            padding: AppSpacing.cardInsetsCompact,
            onTap: () => onSelect(entry),
            child: Row(
              children: [
                NovaBadge(id: entry.id, size: 48),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(row.name, style: type.bodyStrong),
                      const SizedBox(height: AppSpacing.xs),
                      Text(summary, style: type.bodySub),
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                AppIcon(status.icon, color: status.color(colors)),
              ],
            ),
          ),
        );
      },
    );
  }
}
