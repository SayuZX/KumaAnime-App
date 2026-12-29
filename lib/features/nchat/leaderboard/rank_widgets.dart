import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaRankCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

import 'rank_repository.dart';

class _Movement extends StatelessWidget {
  const _Movement(this.change, this.format);
  final int? change;
  final NumberFormat format;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final delta = change;
    if (delta == null)
      return Text(loc.novaRankNew, style: colors.typography.caption);
    if (delta == 0) return Text('–', style: colors.typography.caption);
    final count = format.format(delta.abs());
    final up = delta > 0;
    final color = up ? colors.success : colors.danger;
    return Semantics(
      label: up ? loc.novaRankUp(count) : loc.novaRankDown(count),
      excludeSemantics: true,
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppIcon(
            up ? AppIcons.arrowUp01 : AppIcons.arrowDown01,
            size: AppIconSize.sm,
            color: color,
          ),
          Text(count, style: colors.typography.caption.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _Portrait extends StatelessWidget {
  const _Portrait(this.entry, {required this.user, this.size = 40, this.ring});
  final RankEntry entry;
  final bool user;
  final double size;
  final Color? ring;

  @override
  Widget build(BuildContext context) {
    final settings = NChatSettings.instance;
    final reduced = settings.flag('dataSaver') || settings.flag('lowBandwidth');
    return FluentAvatar(
      userId: user && !reduced ? entry.id : null,
      draftPhoto: true,
      frameId: reduced ? '' : entry.frame,
      avatar: reduced ? '' : entry.avatar,
      name: entry.name,
      size: size,
      ring: ring,
    );
  }
}

class RankPodium extends StatelessWidget {
  const RankPodium({
    super.key,
    required this.items,
    required this.digits,
    required this.onOpen,
    required this.user,
  });
  final bool user;
  final List<RankEntry> items;
  final NumberFormat digits;
  final ValueChanged<RankEntry> onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    return RepaintBoundary(
      child: NovaRankCard(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final index in [1, 0, 2])
              if (items.length > index)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final item = items[index];
                      final color = [
                        colors.warning,
                        colors.accent,
                        colors.textSub,
                      ][index];
                      final first = index == 0;
                      return Semantics(
                        button: true,
                        label: loc.novaRankPlace(digits.format(item.position)),
                        child: InkWell(
                          onTap: () => onOpen(item),
                          borderRadius: BorderRadius.circular(AppRadius.md),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppSpacing.xs,
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (first)
                                  AppIcon(
                                    AppIcons.crown,
                                    color: color,
                                    size: AppIconSize.xl,
                                  ),
                                const SizedBox(height: AppSpacing.xs),
                                _Portrait(
                                  item,
                                  user: user,
                                  size: first ? 56 : 44,
                                  ring: color,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Text(
                                  item.name,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: colors.typography.bodyStrong,
                                ),
                                Text(
                                  digits.format(item.value),
                                  textAlign: TextAlign.center,
                                  style: colors.typography.body,
                                ),
                                _Movement(item.movement, digits),
                                const SizedBox(height: AppSpacing.sm),
                                Container(
                                  width: double.infinity,
                                  alignment: Alignment.topCenter,
                                  padding: EdgeInsets.only(
                                    top: AppSpacing.sm,
                                    bottom: [28.0, 16.0, 8.0][index],
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(AppRadius.md),
                                    ),
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        color.withValues(alpha: .26),
                                        color.withValues(alpha: .06),
                                      ],
                                    ),
                                  ),
                                  child: Text(
                                    '#${digits.format(item.position)}',
                                    style: colors.typography.subtitle,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

class RankLine extends StatelessWidget {
  const RankLine({
    super.key,
    required this.entry,
    required this.digits,
    required this.onOpen,
    required this.user,
  });
  final RankEntry entry;
  final NumberFormat digits;
  final VoidCallback onOpen;
  final bool user;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final stacked =
        MediaQuery.textScalerOf(context).scale(16) > 22 ||
        MediaQuery.sizeOf(context).width < 350;
    final score = Text(
      digits.format(entry.value),
      style: colors.typography.bodyStrong,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: NovaRankCard(
        onTap: onOpen,
        seasonal: false,
        padding: const EdgeInsets.all(AppSpacing.md),
        color: entry.mine
            ? Color.alphaBlend(colors.accentSoft, colors.layer)
            : null,
        child: Row(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 60),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '#${digits.format(entry.position)}',
                    style: colors.typography.bodyStrong,
                  ),
                  _Movement(entry.movement, digits),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            if (!stacked) ...[
              _Portrait(entry, user: user),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(entry.name, style: colors.typography.bodyStrong),
                      if (entry.verified) const NChatVerifiedBadge(),
                      if (entry.mine && user) FluentPill(label: loc.rankingYou),
                    ],
                  ),
                  Wrap(
                    spacing: AppSpacing.xs,
                    runSpacing: AppSpacing.xs,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (entry.handle.isNotEmpty)
                        Text(
                          user ? '@${entry.handle}' : entry.handle,
                          style: colors.typography.caption,
                        ),
                      if (NChatRoleBadge.hasBadge(entry.role))
                        NChatRoleBadge(role: entry.role),
                      if (entry.level > 0) NChatLevelBadge(level: entry.level),
                      if (entry.clanTag.isNotEmpty)
                        NChatClanTag(tag: entry.clanTag),
                      if (entry.badge.isNotEmpty)
                        FluentPill(label: entry.badge),
                    ],
                  ),
                  if (stacked) score,
                ],
              ),
            ),
            if (!stacked) ...[
              const SizedBox(width: AppSpacing.sm),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 92),
                child: score,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class RankScoring extends StatelessWidget {
  const RankScoring({
    super.key,
    required this.page,
    required this.kind,
    required this.period,
  });
  final RankPage page;
  final String kind, period;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final digits = NumberFormat.decimalPattern(loc.localeName);
    final labels = rankMetrics(loc, kind, period);
    final style = context.appColors.typography;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(loc.novaRankScoring, style: style.subtitle),
        const SizedBox(height: AppSpacing.sm),
        for (final factor in page.weights.entries)
          if (labels.containsKey(factor.key))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
              child: Row(
                children: [
                  Expanded(child: Text(labels[factor.key]!, style: style.body)),
                  const SizedBox(width: AppSpacing.sm),
                  Text(
                    '× ${digits.format(factor.value)}',
                    style: style.bodyStrong,
                  ),
                ],
              ),
            ),
        const SizedBox(height: AppSpacing.sm),
        Text(loc.novaRankTies, style: style.bodySub),
        const SizedBox(height: AppSpacing.xs),
        Text(loc.novaRankPrevious, style: style.bodySub),
      ],
    );
  }
}

class PersonalRank extends StatelessWidget {
  const PersonalRank({super.key, required this.page, required this.digits});
  final RankPage page;
  final NumberFormat digits;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final me = page.personal;
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: AppSpacing.sm,
      runSpacing: AppSpacing.xs,
      children: [
        Text(loc.novaRankPersonal, style: colors.typography.caption),
        if (me != null) ...[
          Text(
            '#${digits.format(me.position)}',
            style: colors.typography.subtitle,
          ),
          _Movement(me.movement, digits),
          Text(
            me.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: colors.typography.bodyStrong,
          ),
          Text(digits.format(me.value), style: colors.typography.bodyStrong),
        ] else
          Text(loc.novaRankMissing, style: colors.typography.bodyStrong),
        if (page.region.isNotEmpty)
          FluentPill(label: page.region, icon: AppIcons.globe),
        Text(
          loc.novaRankUpdated(
            DateFormat.yMMMd(loc.localeName)
                .add_jm()
                .format(DateTime.fromMillisecondsSinceEpoch(page.clock.now)),
          ),
          style: colors.typography.caption,
        ),
      ],
    );
  }
}
