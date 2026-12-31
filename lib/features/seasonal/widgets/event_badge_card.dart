import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/domain/badge_models.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:kumaanime/features/badges/widgets/nova_badge_card.dart';
import 'package:material_ui/material_ui.dart';

/// An earned design stays unlocked, but later dates are still separate events.
enum EventBadgeStatus {
  upcoming,
  available,
  unlocked,
  locked,
  expired;

  static EventBadgeStatus forEntry(
    BadgeEntry entry,
    String today, {
    String? occasion,
  }) {
    if (entry.owned && (occasion == null || occasion == entry.eventId))
      return unlocked;
    final date = occasion ?? entry.eventId;
    if (date == null) return locked;
    final order = date.compareTo(today);
    if (order < 0) return expired;
    if (order > 0) return upcoming;
    return available;
  }

  String label(BadgeLabels labels) => switch (this) {
    upcoming => labels.upcoming,
    available => labels.available,
    unlocked => labels.unlocked,
    locked => labels.locked,
    expired => labels.expired,
  };

  Object get icon => switch (this) {
    upcoming => AppIcons.clock01,
    available => AppIcons.calendar03,
    unlocked => AppIcons.checkmarkCircle02,
    locked => AppIcons.lock,
    expired => AppIcons.calendarRemove01,
  };

  Color color(AppColors colors) => switch (this) {
    available => colors.accent,
    unlocked => colors.success,
    upcoming || locked || expired => colors.textSub,
  };
}

class EventBadgeCard extends StatelessWidget {
  const EventBadgeCard({
    super.key,
    required this.entry,
    required this.today,
    required this.equipped,
    required this.onTap,
  });

  final BadgeEntry entry;
  final String today;
  final bool equipped;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final status = EventBadgeStatus.forEntry(entry, today);
    return NovaBadgeCard(
      entry: entry,
      onTap: onTap,
      equipped: equipped,
      status: (
        label: status.label(labels),
        icon: status.icon,
        color: status.color(context.appColors),
      ),
    );
  }
}
