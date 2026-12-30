import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaRankCard, NovaQuestCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/nchat/quests/period.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'art/emblem.dart';
import 'progress_state.dart';
import 'progress_text.dart';

class NovaProgressIndicator extends StatelessWidget {
  const NovaProgressIndicator({
    super.key,
    required this.value,
    required this.target,
    this.start = 0,
    this.label,
    this.color,
  });
  final int value, target, start;
  final String? label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final text = label ?? '${loc.number(value)} / ${loc.number(target)}';
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FluentProgressBar(
            value: target <= start ? 1 : (value - start) / (target - start),
            height: AppSpacing.itemTight,
            color: color,
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(text, style: context.appColors.typography.caption),
        ],
      ),
    );
  }
}

class RankSummary extends StatelessWidget {
  const RankSummary({
    super.key,
    required this.state,
    this.onTap,
    this.compact = false,
  });
  final ProgressState state;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) => RankOverview(
    xp: state.xp,
    level: state.level,
    levelStart: state.levelStart,
    levelEnd: state.levelEnd,
    rank: state.rank,
    seasonRank: state.seasonRank,
    seasonXp: state.seasonXp,
    seasonEnd: state.seasonEnd,
    clock: state.clock,
    streak: state.streak,
    memberDays: state.memberDays,
    onTap: onTap,
    compact: compact,
  );
}

class RankOverview extends StatelessWidget {
  const RankOverview({
    super.key,
    required this.xp,
    required this.level,
    this.levelStart,
    this.levelEnd,
    required this.rank,
    required this.seasonRank,
    required this.seasonXp,
    required this.seasonEnd,
    required this.clock,
    required this.streak,
    this.memberDays = 0,
    this.onTap,
    this.compact = false,
  });

  final int xp, level, seasonXp, seasonEnd, streak, memberDays;
  final int? levelStart, levelEnd;
  final NovaRank rank, seasonRank;
  final ServerClock clock;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = colors.typography;
    final loc = AppLocalizations.of(context);
    final tint = ProgressArt.rankTint(rank);
    final large = MediaQuery.textScalerOf(context).scale(16) > 22;
    final next = levelEnd ?? (level + 1) * (level + 1) * 100;
    final emblem = NovaRankBadge(
      rank: rank.index,
      size: compact || large ? ProgressArt.profile : ProgressArt.hero,
    );
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '${loc.ncLevel(level)}  ·  ${loc.number(xp)} XP',
          style: type.bodySub,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(rank.label(loc), style: compact ? type.title : type.display),
        const SizedBox(height: AppSpacing.sm),
        NovaProgressIndicator(
          value: xp,
          start: levelStart ?? level * level * 100,
          target: next,
          label: loc.toLevel(next - xp, level + 1),
        ),
      ],
    );
    return NovaRankCard(
      seasonal: false,
      onTap: onTap,
      color: Color.alphaBlend(
        tint.withValues(alpha: colors.isDark ? .1 : .07),
        colors.layer,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (large) ...[
            Center(child: emblem),
            info,
          ] else
            Row(
              children: [
                emblem,
                const SizedBox(width: AppSpacing.md),
                Expanded(child: info),
                if (onTap != null)
                  const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
              ],
            ),
          const SizedBox(height: AppSpacing.md),
          Wrap(
            spacing: AppSpacing.md,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NovaRankBadge(
                    rank: seasonRank.index,
                    size: ProgressArt.badge,
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(loc.seasonLabel, style: type.caption),
                        Text(
                          '${seasonRank.label(loc)} · ${loc.number(seasonXp)} XP',
                          style: type.bodyStrong,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              if (compact)
                Text(
                  '${loc.memberDaysLabel}: ${loc.number(memberDays)}',
                  style: type.caption,
                )
              else
                Text(loc.novaQuestStreak(streak), style: type.bodyStrong),
            ],
          ),
          if (!compact && seasonEnd > 0) ...[
            const SizedBox(height: AppSpacing.sm),
            PeriodCountdown(clock: clock, end: seasonEnd),
          ],
        ],
      ),
    );
  }
}

class NovaAchievementCard extends StatelessWidget {
  const NovaAchievementCard({
    super.key,
    required this.item,
    required this.onTap,
    this.pinned = false,
    this.mission = false,
    this.current = false,
  });
  final ProgressItem item;
  final VoidCallback onTap;
  final bool pinned, mission, current;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final type = colors.typography;
    final name = item.title(loc);
    final header = item.rank != null
        ? '${loc.number(item.target)} XP'
        : mission
        ? rankingPeriods(loc)[item.period]
        : loc.categoryName(item.category);
    final status = item.claimable
        ? loc.novaQuestReady
        : item.claimed
        ? loc.earnedLabel
        : item.completed
        ? loc.unlockedLabel
        : loc.lockedLabel;
    final reward = loc.rewardLabel(item.reward);
    return NovaQuestCard(
      seasonal: false,
      onTap: onTap,
      color: current ? colors.accentSoft : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: AchievementArt(item: item, label: name),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (header != null) Text(header, style: type.caption),
                    Text(name, style: type.subtitle),
                    if (item.rank == null)
                      Text(loc.rarityName(item.rarity), style: type.bodySub),
                  ],
                ),
              ),
              if (pinned)
                AppIcon(
                  AppIcons.pin,
                  semanticLabel: loc.showcaseLabel,
                  color: colors.accent,
                ),
              const AppIcon(AppIcons.arrowRight01, size: AppIconSize.sm),
            ],
          ),
          const SizedBox(height: AppSpacing.sm),
          if (item.description(loc).isNotEmpty)
            Text(item.description(loc), style: type.body),
          const SizedBox(height: AppSpacing.md),
          if (!item.completed)
            NovaProgressIndicator(value: item.progress, target: item.target),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (reward.isNotEmpty) Text(reward, style: type.bodySub),
              Text(
                current ? '${loc.novaRankPersonal} · $status' : status,
                style: type.bodyStrong.copyWith(
                  color: item.claimable
                      ? colors.accent
                      : item.completed
                      ? colors.success
                      : colors.textSub,
                ),
              ),
            ],
          ),
          if (item.unlockedAt > 0 || item.resetAt > 0) ...[
            const SizedBox(height: AppSpacing.xs),
            Text(
              item.unlockedAt > 0
                  ? '${loc.unlockedLabel} · ${loc.dateAt(item.unlockedAt)}'
                  : loc.ncEndsAt(loc.dateAt(item.resetAt, time: true)),
              style: type.caption,
            ),
          ],
        ],
      ),
    );
  }
}
