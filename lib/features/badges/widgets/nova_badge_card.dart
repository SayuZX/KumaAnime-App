import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/badge_models.dart';
import '../presentation/badge_labels.dart';
import 'nova_badge.dart';

class NovaBadgeCard extends StatelessWidget {
  const NovaBadgeCard({
    super.key,
    required this.entry,
    required this.onTap,
    this.equipped = false,
    this.status,
  });

  final BadgeEntry entry;
  final VoidCallback onTap;
  final bool equipped;
  final ({String label, Object icon, Color color})? status;

  @override
  Widget build(BuildContext context) {
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final name = entry.name(labels.locale);
    final rarity = labels.rarity(entry.rarity);
    final accent = badgeRarityColor(context, entry.rarity);
    final state = status?.label ?? (entry.owned ? labels.unlocked : labels.locked);
    final tracking = !entry.owned && entry.target > 1;
    return Semantics(
      button: true,
      selected: equipped,
      label: [name, rarity, state, if (equipped) labels.equipped].join(', '),
      value: tracking ? labels.ratio(entry.progress, entry.target) : null,
      onTap: onTap,
      excludeSemantics: true,
      child: AppCard(
        color: equipped ? colors.selected : colors.layer,
        padding: const EdgeInsets.all(AppSpacing.sm),
        onTap: onTap,
        child: Column(
          children: [
            Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  width: double.infinity,
                  height: status == null ? 64 : 56,
                  child: Center(child: NovaBadge(id: entry.id, size: 56)),
                ),
                if (equipped || (!entry.owned && status == null))
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: AppIcon(
                      equipped ? AppIcons.pin : AppIcons.lock,
                      color: equipped ? colors.accent : colors.textSub,
                      size: 16,
                    ),
                  ),
              ],
            ),
            const SizedBox(height: AppSpacing.xs),
            Expanded(
              child: Center(
                child: Text(name, textAlign: TextAlign.center, maxLines: 2,
                  overflow: TextOverflow.ellipsis, style: type.bodyStrong),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(color: accent, shape: BoxShape.circle),
                  child: const SizedBox.square(dimension: 7),
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(child: Text(rarity, style: type.caption, maxLines: 1, overflow: TextOverflow.ellipsis)),
              ],
            ),
            if (status case final detail?) ...[
              const SizedBox(height: AppSpacing.xs),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  AppIcon(detail.icon, size: 14, color: detail.color),
                  const SizedBox(width: AppSpacing.xs),
                  Flexible(child: Text(detail.label, style: type.caption.copyWith(color: colors.text),
                    maxLines: 1, overflow: TextOverflow.ellipsis)),
                ],
              ),
            ] else ...[
              const SizedBox(height: AppSpacing.sm),
              if (tracking)
                FluentProgressBar(value: (entry.progress / entry.target).clamp(0, 1), color: accent)
              else
                const SizedBox(height: 4),
            ],
          ],
        ),
      ),
    );
  }
}
