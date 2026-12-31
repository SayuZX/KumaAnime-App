import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/seasonal/models/seasonal_calendar.dart';
import 'package:kumaanime/features/seasonal/widgets/event_badge_card.dart';
import 'package:kumaanime/features/seasonal/widgets/event_badge_preview.dart';
import 'package:material_ui/material_ui.dart';

import '../data/badge_registry.dart';
import '../domain/badge_models.dart';
import '../widgets/nova_badge.dart';
import '../widgets/nova_badge_preview.dart';
import 'badge_labels.dart';

enum BadgeEdit { add, remove, earlier, later }

class BadgeShowcase extends StatelessWidget {
  const BadgeShowcase({
    super.key,
    required this.items,
    required this.onSelect,
    required this.onMove,
    required this.onAdd,
  });

  final List<BadgeEntry> items;
  final ValueChanged<BadgeEntry> onSelect;
  final void Function(int from, int to) onMove;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    return AppCard(
      padding: AppSpacing.cardInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(labels.featured, style: type.subtitle)),
              Semantics(
                liveRegion: true,
                child: Text(labels.ratio(items.length, BadgeRegistry.maxFeaturedBadges), style: type.bodyStrong),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (items.isNotEmpty) ...[
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: [
                for (var index = 0; index < items.length; index++) _slot(context, index),
                if (items.length < BadgeRegistry.maxFeaturedBadges)
                  AppIconButton(icon: AppIcons.addCircle, tooltip: labels.add, onPressed: onAdd),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
          ],
          Text(items.length > 1 ? labels.dragHint : labels.choose, style: type.bodySub),
          if (items.isEmpty)
            AppButton.subtle(icon: AppIcons.add01, label: labels.add, onPressed: onAdd),
        ],
      ),
    );
  }

  Widget _slot(BuildContext context, int index) {
    final badge = items[index];
    final colors = context.appColors;
    final labels = BadgeLabels.of(context);
    final art = Semantics(
      excludeSemantics: true,
      label: labels.badgeName(badge.name(labels.locale)),
      child: NovaBadge(id: badge.id, size: 40),
    );
    final control = SizedBox.square(
      dimension: AppSpacing.touchTarget,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => onSelect(badge),
        child: Center(child: art),
      ),
    );
    if (items.length == 1) return control;
    return DragTarget<int>(
      key: ValueKey('featured-${badge.id}'),
      onWillAcceptWithDetails: (details) => details.data != index,
      onAcceptWithDetails: (details) => onMove(details.data, index),
      builder: (context, candidates, rejected) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: candidates.isEmpty ? Colors.transparent : colors.selected,
        ),
        child: Draggable<int>(
          data: index,
          affinity: Axis.horizontal,
          maxSimultaneousDrags: 1,
          feedback: Material(type: MaterialType.transparency, child: NovaBadge(id: badge.id, size: 52)),
          childWhenDragging: Opacity(opacity: .25, child: control),
          child: control,
        ),
      ),
    );
  }
}

class BadgeDetails extends StatelessWidget {
  const BadgeDetails({
    super.key,
    required this.entry,
    required this.events,
    required this.equipped,
    required this.editable,
    this.today,
    this.occasions = const [],
  });

  final BadgeEntry entry;
  final Iterable<BadgeEvent> events;
  final List<String> equipped;
  final bool editable;
  final String? today;
  final List<SeasonalOccasion> occasions;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final index = equipped.indexOf(entry.id);
    final full = index < 0 && equipped.length >= BadgeRegistry.maxFeaturedBadges;
    final requirement = entry.requirement(labels.locale);
    final rarity = badgeRarityColor(context, entry.rarity);
    final seasonal = entry.group == 'event';
    final status = switch (today) {
      final day? when seasonal => EventBadgeStatus.forEntry(entry, day).label(labels),
      _ => entry.owned ? labels.unlocked : labels.locked,
    };
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(child: seasonal ? EventBadgePreview(entry: entry) : NovaBadgePreview(id: entry.id)),
        const SizedBox(height: AppSpacing.md),
        Text(entry.name(labels.locale), textAlign: TextAlign.center, style: type.title),
        const SizedBox(height: AppSpacing.xs),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          children: [
            FluentBadge(label: labels.rarity(entry.rarity), color: colors.tint(rarity), textColor: colors.text),
            Text(status, style: type.bodyStrong),
            if (index >= 0) Text(labels.equipped, style: type.bodyStrong),
          ],
        ),
        if (entry.obtainedAt case final int at)
          Text('${labels.collected} · ${seasonal && entry.eventId != null ? labels.eventDate(entry.eventId!) : labels.date(at)}',
            style: type.bodySub, textAlign: TextAlign.center),
        if (requirement.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          Text(labels.requirement, style: type.subtitle),
          const SizedBox(height: AppSpacing.xs),
          Text(requirement, style: type.body),
        ],
        if (today case final day? when occasions.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          EventBadgeDates(entry: entry, occasions: occasions, today: day),
        ],
        if (!seasonal && !entry.owned && entry.target > 0) ...[
          const SizedBox(height: AppSpacing.sm),
          FluentProgressBar(value: (entry.progress / entry.target).clamp(0, 1)),
          const SizedBox(height: AppSpacing.xs),
          Text(labels.ratio(entry.progress, entry.target), style: type.caption),
        ],
        for (final event in events) ...[
          const SizedBox(height: AppSpacing.md),
          Text(event.title(labels.locale), style: type.subtitle),
          if (event.description(labels.locale) != requirement)
            Text(event.description(labels.locale), style: type.body),
          Text(eventPeriod(labels, event), style: type.bodySub),
        ],
        if (entry.owned && editable) ...[
          const SizedBox(height: AppSpacing.lg),
          if (index >= 0 && equipped.length > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                AppIconButton(
                  icon: AppIcons.arrowLeft01,
                  tooltip: labels.earlier,
                  onPressed: index == 0 ? null : () => Navigator.pop(context, BadgeEdit.earlier),
                ),
                Text(labels.ratio(index + 1, equipped.length), style: type.bodyStrong),
                AppIconButton(
                  icon: AppIcons.arrowRight01,
                  tooltip: labels.later,
                  onPressed: index == equipped.length - 1 ? null : () => Navigator.pop(context, BadgeEdit.later),
                ),
              ],
            ),
          if (full)
            Text(labels.full, style: type.bodyStrong, textAlign: TextAlign.center)
          else
            AppButton.primary(
              expand: true,
              label: index >= 0 ? labels.remove : labels.add,
              onPressed: () => Navigator.pop(context, index >= 0 ? BadgeEdit.remove : BadgeEdit.add),
            ),
        ],
      ],
    );
  }
}

String eventPeriod(BadgeLabels labels, BadgeEvent event) => [
  if (event.start > 0) labels.date(event.start),
  event.end > 0 ? labels.date(event.end) : labels.ongoing,
].join(' – ');
