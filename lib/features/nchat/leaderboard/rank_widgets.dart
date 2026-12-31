import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaRankCard;
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/progression/art/emblem.dart';
import 'package:kumaanime/features/progression/progress_state.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

import 'rank_repository.dart';

// Only player IDs resolve to a privacy-filtered decoration selection.
Widget _playerPlate(RankEntry entry, bool user, Widget child) =>
    user && entry.id.isNotEmpty
    ? NovaNameplate(uid: entry.id, inChat: false, child: child)
    : child;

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
    final decorate = user && entry.avatarVisible && !reduced;
    return FluentAvatar(
      userId: decorate ? entry.id : null,
      draftPhoto: true,
      frameId: decorate ? entry.frame : '',
      decorationId: decorate ? entry.decoration : '',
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
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.sm,
          AppSpacing.lg,
          AppSpacing.sm,
          0,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final index in [1, 0, 2])
              if (items.length > index)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final item = items[index];
                      final alloy = const [
                        NovaRank.gold,
                        NovaRank.silver,
                        NovaRank.bronze,
                      ][index];
                      final color = ProgressArt.rankTint(alloy);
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
                                Stack(
                                  alignment: Alignment.bottomCenter,
                                  children: [
                                    Padding(
                                      padding: const EdgeInsets.only(
                                        bottom: AppSpacing.lg,
                                      ),
                                      child: _Portrait(
                                        item,
                                        user: user,
                                        size: first
                                            ? ProgressArt.profile
                                            : ProgressArt.tile,
                                        ring: color,
                                      ),
                                    ),
                                    if (item.rank case final rank?)
                                      NovaRankBadge(
                                        rank: rank.index,
                                        size: first ? 32 : 28,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                _playerPlate(
                                  item,
                                  user,
                                  SizedBox(
                                    width: double.infinity,
                                    child: Text(
                                      item.name,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: colors.typography.bodyStrong,
                                    ),
                                  ),
                                ),
                                if (user)
                                  NovaBadgeRow(
                                    uid: item.id,
                                    verified: item.verified,
                                    size: 24,
                                  )
                                else if (item.verified)
                                  const NChatVerifiedBadge(),
                                Text(
                                  digits.format(item.value),
                                  textAlign: TextAlign.center,
                                  style: colors.typography.bodyStrong,
                                ),
                                if (item.clanTag.isNotEmpty)
                                  Text(
                                    '[${item.clanTag}]',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: colors.typography.caption,
                                  ),
                                _Movement(item.movement, digits),
                                const SizedBox(height: AppSpacing.sm),
                                Container(
                                  width: double.infinity,
                                  alignment: Alignment.topCenter,
                                  padding: EdgeInsets.only(
                                    top: AppSpacing.sm,
                                    bottom: const [
                                      AppSpacing.largeGap,
                                      AppSpacing.lg,
                                      AppSpacing.sm,
                                    ][index],
                                  ),
                                  decoration: BoxDecoration(
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(AppRadius.md),
                                    ),
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.bottomCenter,
                                      colors: [
                                        color.withValues(alpha: .53),
                                        color.withValues(alpha: .22),
                                        color.withValues(alpha: .05),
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

class NovaLeaderboardTile extends StatelessWidget {
  const NovaLeaderboardTile({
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
    final type = colors.typography;
    final loc = AppLocalizations.of(context);
    final stacked =
        MediaQuery.textScalerOf(context).scale(16) > 22 ||
        MediaQuery.sizeOf(context).width < 350;
    final score = Text(digits.format(entry.value), style: type.bodyStrong);
    final place = Text(
      '#${digits.format(entry.position)}',
      style: type.bodyStrong,
    );
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _playerPlate(entry, user, Text(entry.name, style: type.bodyStrong)),
            if (user)
              NovaBadgeRow(uid: entry.id, verified: entry.verified, size: 24)
            else if (entry.verified)
              const NChatVerifiedBadge(),
            if (entry.mine && user) Text(loc.rankingYou, style: type.caption),
          ],
        ),
        Wrap(
          spacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (entry.rank case final rank?) ...[
              NovaRankBadge(rank: rank.index, size: 24),
              Text(rank.label(loc), style: type.caption),
            ],
            if (entry.clanTag.isNotEmpty)
              Text('[${entry.clanTag}]', style: type.caption),
            if (entry.level > 0)
              Text(loc.ncLevel(entry.level), style: type.caption),
            if (entry.handle.isNotEmpty)
              Text(
                user ? '@${entry.handle}' : entry.handle,
                style: type.caption,
              ),
          ],
        ),
        if (stacked)
          Wrap(
            spacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [place, score, _Movement(entry.movement, digits)],
          ),
      ],
    );
    final row = InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Row(
            children: [
              if (!stacked) ...[
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSpacing.touchTarget,
                  ),
                  child: place,
                ),
                const SizedBox(width: AppSpacing.sm),
              ],
              _Portrait(entry, user: user),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: label),
              if (!stacked) ...[
                const SizedBox(width: AppSpacing.sm),
                ConstrainedBox(
                  constraints: const BoxConstraints(
                    maxWidth: AppSpacing.touchTarget * 2,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [score, _Movement(entry.movement, digits)],
                  ),
                ),
              ],
            ],
          ),
        ),
    );
    return Material(
      color: entry.mine ? colors.accentSoft : colors.layer,
      child: row,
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
  const PersonalRank({
    super.key,
    required this.page,
    required this.digits,
    this.user = true,
    this.compact = false,
  });
  final bool user, compact;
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
          if (!compact) _Portrait(me, user: user, size: ProgressArt.badge),
          if (me.rank case final rank?)
            NovaRankBadge(rank: rank.index, size: ProgressArt.badge),
          Text(
            '#${digits.format(me.position)}',
            style: colors.typography.subtitle,
          ),
          _Movement(me.movement, digits),
          if (!compact && me.clanTag.isNotEmpty)
            Text('[${me.clanTag}]', style: colors.typography.caption),
          if (!compact)
            _playerPlate(
              me,
              user,
              Text(
                me.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: colors.typography.bodyStrong,
              ),
            ),
          if (!compact && user)
            NovaBadgeRow(uid: me.id, verified: me.verified, size: 24),
          Text(digits.format(me.value), style: colors.typography.bodyStrong),
        ] else
          Text(loc.novaRankMissing, style: colors.typography.bodyStrong),
        if (!compact && page.region.isNotEmpty)
          FluentPill(label: page.region, icon: AppIcons.globe),
        if (!compact)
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
