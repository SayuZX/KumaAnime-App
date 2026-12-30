import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/badges/presentation/badge_labels.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart'
    show NovaCosmeticPicker, DecorationSlot;
import 'package:kumaanime/features/nchat/quests/period.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/logic/cosmetics.dart' show profileFrames;
import 'package:kumaanime/ui/android/pages/monetization/monetizationRoutes.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:material_ui/material_ui.dart';

import 'frame_reward.dart';
import 'progress_state.dart';
import 'progress_text.dart';

Future<void> openRewardCollection(
  BuildContext context, [
  ProgressReward? reward,
]) async {
  final owner = SocialService.instance.memberUid;
  if (owner == null) return;
  if (reward?.slot == 'avatar') {
    final frame = profileFrames
        .where((item) => item.premium && item.id == reward!.cosmetic)
        .firstOrNull;
    if (frame != null) {
      await AppBottomSheet.show<void>(
        context,
        title: AppLocalizations.of(context).epProfileFrame,
        child: FrameReward(frame: frame, owner: owner),
      );
      return;
    }
  }
  await AndroidRoutes.push<void>(
    context,
    NovaCosmeticPicker(
      initialSlot: switch (reward?.slot) {
        'effect' => DecorationSlot.effect,
        'nameplate' => DecorationSlot.nameplate,
        _ => DecorationSlot.avatar,
      },
    ),
  );
}

class ClaimReceipt extends StatelessWidget {
  const ClaimReceipt({super.key, required this.claim});
  final RewardClaim claim;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final badge = BadgeRegistry.canonicalId(claim.reward.badge);
    final rank = BadgeRegistry.rankIds.indexOf(badge);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: badge.isEmpty ? null : NovaBadge(id: badge, size: 48),
      title: Text(
        rank < 0
            ? loc.progressionText(claim.title, claim.titleId)
            : NovaRank.values[rank].label(loc),
        style: type.bodyStrong,
      ),
      subtitle: Text(
        '${loc.rewardLabel(claim.reward)}\n${loc.dateAt(claim.at, time: true)}',
        style: type.bodySub,
      ),
      trailing: claim.reward.cosmetic.isEmpty
          ? null
          : const AppIcon(AppIcons.arrowRight01),
      onTap: claim.reward.cosmetic.isEmpty
          ? null
          : () => openRewardCollection(context, claim.reward),
    );
  }
}

class ProgressReport extends StatefulWidget {
  const ProgressReport({super.key, required this.state});
  final ProgressState state;

  @override
  State<ProgressReport> createState() => _ProgressReportState();
}

class _ProgressReportState extends State<ProgressReport> {
  String _period = 'weekly';
  bool _seasonal = false;

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    final periods = rankingPeriods(loc);
    final history = _seasonal ? state.seasonHistory : state.history;
    final labels = {
      'xp': loc.novaRankXp,
      'login': loc.progressionText('Days signed in', 'Hari masuk'),
      'watch': loc.progressionText('Viewing milestones', 'Pencapaian tontonan'),
      'reading': loc.progressionText(
        'Reading milestones',
        'Pencapaian membaca',
      ),
      'music': loc.progressionText('Tracks saved', 'Lagu disimpan'),
      'completion': loc.novaRankQuests,
      'community': loc.progressionText('Community XP', 'XP komunitas'),
      'clan': loc.progressionText('Clan XP', 'XP klan'),
      'world': loc.novaRankWorld,
    };
    final data = state.report[_period];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NovaTabBar<String>(
          values: periods.keys.toList(),
          selected: _period,
          labelOf: (key) => periods[key]!,
          onChanged: (key) => setState(() => _period = key),
        ),
        const SizedBox(height: AppSpacing.md),
        if (data != null)
          AppSurface(
            padding: AppSpacing.cardInsets,
            child: Column(
              children: [
                for (final entry in labels.entries)
                  if (data[entry.key] case final count?)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.sm,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(entry.value, style: type.bodySub),
                          ),
                          const SizedBox(width: AppSpacing.md),
                          Text(loc.number(count), style: type.subtitle),
                        ],
                      ),
                    ),
              ],
            ),
          ),
        const SizedBox(height: AppSpacing.md),
        AppButton.secondary(
          label: loc.orbsWalletBalanceOf(loc.number(state.balance)),
          icon: AppIcons.gift,
          onPressed: () => MonetizationRoutes.open<void>(
            context,
            MonetizationRoutes.orbsLedger,
          ),
        ),
        AppButton.text(
          label: loc.collection,
          icon: AppIcons.award01,
          onPressed: () => openRewardCollection(context),
        ),
        const SizedBox(height: AppSpacing.lg),
        Text(loc.rankHistory, style: type.title),
        NovaTabBar<bool>(
          values: const [false, true],
          selected: _seasonal,
          labelOf: (season) => season ? loc.seasonLabel : BadgeLabels(loc).lifetime,
          onChanged: (value) => setState(() => _seasonal = value),
        ),
        if (history.isEmpty) Text(loc.historyEmpty, style: type.bodySub),
        for (final row in history)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: NovaRankBadge(rank: row.rank.index, size: 48),
            title: Text(row.rank.label(loc), style: type.subtitle),
            subtitle: Text(
              [
                if (_seasonal && row.seasonId.isNotEmpty) row.seasonId,
                loc.dateAt(row.at),
                '${loc.number(row.xp)} XP',
              ].join(' · '),
              style: type.bodySub,
            ),
          ),
        const SizedBox(height: AppSpacing.lg),
        Text(loc.rewardsHistory, style: type.title),
        if (state.rewards.claims.isEmpty)
          Text(
            loc.progressionText(
              'No rewards collected yet.',
              'Belum ada hadiah yang dikoleksi.',
            ),
            style: type.bodySub,
          ),
      ],
    );
  }
}
