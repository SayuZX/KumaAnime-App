import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/quests/period.dart';
import 'package:kumaanime/features/progression/progress_cards.dart' show RankOverview;
import 'package:kumaanime/features/progression/progress_state.dart' show NovaRank;
import 'package:material_ui/material_ui.dart';

import '../controllers/badge_controller.dart';
import '../data/badge_registry.dart';
import '../domain/badge_models.dart';
import '../widgets/nova_rank_badge.dart';
import '../widgets/nova_rank_progress.dart';
import 'badge_labels.dart';

class BadgeRanks extends StatefulWidget {
  const BadgeRanks({super.key, required this.controller, required this.onPreview});

  final BadgeController controller;
  final ValueChanged<BadgeEntry> onPreview;

  @override
  State<BadgeRanks> createState() => _BadgeRanksState();
}

class _BadgeRanksState extends State<BadgeRanks> {
  bool _season = false;

  @override
  Widget build(BuildContext context) {
    final source = widget.controller;
    final labels = BadgeLabels.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final xp = _season ? source.seasonXp : source.xp;
    final current = _season ? source.seasonRank : source.rank;
    final history = _season ? source.seasonHistory : source.history;
    final thresholds = source.thresholds;
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RankOverview(
                xp: source.xp,
                level: source.level,
                rank: NovaRank.values[source.rank],
                seasonRank: NovaRank.values[source.seasonRank],
                seasonXp: source.seasonXp,
                seasonEnd: source.seasonEnd,
                clock: ServerClock(source.now),
                streak: source.streak,
              ),
              const SizedBox(height: AppSpacing.md),
              NovaRankProgress(xp: xp, rank: current, thresholds: thresholds),
              const SizedBox(height: AppSpacing.lg),
              FluentSegmented<bool>(
                values: const [false, true],
                selected: _season,
                labelOf: (season) => season ? labels.season : labels.lifetime,
                margin: EdgeInsets.zero,
                onChanged: (season) => setState(() => _season = season),
              ),
              const SizedBox(height: AppSpacing.md),
              Text(labels.milestones, style: type.subtitle),
              const SizedBox(height: AppSpacing.sm),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: thresholds.length,
          itemBuilder: (context, index) {
            final entry = index < BadgeRegistry.rankIds.length ? source.entry(BadgeRegistry.rankIds[index]) : null;
            final active = index == current;
            return Material(
              color: active ? colors.selected : Colors.transparent,
              borderRadius: BorderRadius.circular(AppRadius.md),
              child: InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: entry == null ? null : () => widget.onPreview(entry),
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  child: Row(
                    children: [
                      NovaRankBadge(rank: index, size: 48),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(novaRankName(index, labels), style: type.bodyStrong),
                            Text('${labels.number(thresholds[index])} XP', style: type.bodySub),
                          ],
                        ),
                      ),
                      AppIcon(
                        index <= current ? AppIcons.checkmarkCircle02 : AppIcons.lock,
                        semanticLabel: index <= current ? labels.unlocked : labels.locked,
                        color: index <= current ? colors.success : colors.textSub,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (source.multiplier > 1) Text(labels.boost(source.multiplier), style: type.bodyStrong),
                if (source.dailyXpLimit > 0) Text(labels.limit(source.dailyXpLimit), style: type.bodySub),
                const SizedBox(height: AppSpacing.md),
                Text(labels.rankHistory, style: type.subtitle),
              ],
            ),
          ),
        ),
        if (history.isEmpty)
          SliverToBoxAdapter(child: Text(labels.noHistory, style: type.bodySub))
        else
          SliverList.builder(
            itemCount: history.length,
            itemBuilder: (context, index) {
              final item = history[index];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  children: [
                    NovaRankBadge(rank: item.rank, size: 32),
                    const SizedBox(width: AppSpacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${novaRankName(item.rank, labels)} · ${labels.number(item.xp)} XP', style: type.bodyStrong),
                          Text([labels.date(item.at), if (item.seasonId.isNotEmpty) item.seasonId].join(' · '), style: type.bodySub),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
      ],
    );
  }
}
