import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart'
    show NovaQuestCard;
import 'package:kumaanime/core/monetization/referralService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

import 'period.dart';
import 'quest_repository.dart';

String missionOrbs(AppLocalizations loc, NumberFormat digits, int amount) =>
    amount == 1
    ? loc.novaQuestOneOrb
    : loc.novaQuestReward(digits.format(amount));

Map<String, String> categories(AppLocalizations loc) => {
  ...(rankingPeriods(loc)..remove('all')),
  'event': loc.novaQuestEvent,
  'social': loc.novaQuestSocial,
  'clan': loc.ncClan,
  'community': loc.ncKindCommunity,
  'world': loc.novaQuestWorld,
  'achievement': loc.novaQuestAchievement,
};

Object _icon(Mission item) => switch (item.category) {
  'world' => AppIcons.gameController03,
  'clan' => AppIcons.crown,
  'community' || 'social' => AppIcons.userGroup,
  'achievement' => item.verified ? AppIcons.checkmarkBadge01 : AppIcons.award01,
  'event' => AppIcons.gift,
  _ => AppIcons.calendar03,
};

class MissionSummary extends StatelessWidget {
  const MissionSummary({
    super.key,
    required this.item,
    required this.state,
    required this.busy,
    required this.onAction,
    this.detail = false,
  });
  final Mission item;
  final MissionState state;
  final bool busy, detail;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final theme = context.appColors;
    final digits = NumberFormat.decimalPattern(loc.localeName);
    final checkIn = item.destination == 'checkin';
    final action = item.ready
        ? loc.ncClaim
        : item.verified || (item.referral && item.complete)
        ? loc.ncOpen
        : item.referral
        ? loc.ncInviteFriends
        : checkIn
        ? loc.novaQuestCheckIn
        : loc.novaQuestOpen;
    final showAction =
        item.ready ||
        item.verified ||
        item.referral ||
        (!item.claimed &&
            item.destination.isNotEmpty &&
            (!checkIn || !state.checkedIn));
    final referral = item.referral
        ? ReferralService.instance.config.value
        : null;
    final reward = referral?.signupReward?.orbs ?? item.reward;
    final end = referral?.endAt?.millisecondsSinceEpoch ?? item.end;
    final target = digits.format(item.target);
    final progress = digits.format(item.progress);
    final hint = item.description(loc, target);
    final title = item.title(loc);
    final settings = NChatSettings.instance;
    final artwork = settings.flag('dataSaver') || settings.flag('lowBandwidth')
        ? ''
        : item.artwork;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (detail && artwork.isNotEmpty) ...[
          AspectRatio(
            aspectRatio: 16 / 7,
            child: FluentPoster(url: artwork, radius: AppRadius.lg),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!detail && artwork.isNotEmpty)
              SizedBox.square(
                dimension: 48,
                child: FluentPoster(url: artwork, radius: AppRadius.md),
              )
            else
              Container(
                padding: const EdgeInsets.all(AppSpacing.sm),
                decoration: BoxDecoration(
                  color: theme.accentSoft,
                  borderRadius: BorderRadius.circular(AppRadius.md),
                ),
                child: AppIcon(
                  _icon(item),
                  size: AppIconSize.lg,
                  color: theme.accent,
                ),
              ),
            const SizedBox(width: AppSpacing.md),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: AppSpacing.xs,
                    children: [
                      Text(
                        categories(loc)[item.category]!,
                        style: theme.typography.caption,
                      ),
                      if (item.sponsor.isNotEmpty)
                        Text(
                          '· ${item.sponsor}',
                          style: theme.typography.caption,
                        ),
                      if (item.data['sponsorVerified'] == true)
                        const NChatVerifiedBadge(),
                    ],
                  ),
                  Text(title, style: theme.typography.bodyStrong),
                ],
              ),
            ),
            if (detail)
              AppIconButton(
                icon: AppIcons.copy01,
                tooltip: loc.ncCopy,
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: title));
                  AppNotification.success(loc.accountCopied);
                },
              ),
          ],
        ),
        if (hint.isNotEmpty && (detail || item.verified || item.referral)) ...[
          const SizedBox(height: AppSpacing.sm),
          Text(hint, style: theme.typography.bodySub),
        ],
        if (item.target > 0) ...[
          const SizedBox(height: AppSpacing.md),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                  child: LinearProgressIndicator(
                    minHeight: 6,
                    value: item.complete || item.progress >= item.target
                        ? 1.0
                        : item.progress / item.target,
                    color: item.complete ? theme.success : theme.accent,
                    backgroundColor: theme.layerAlt,
                    semanticsLabel: title,
                  ),
                ),
              ),
              const SizedBox(width: AppSpacing.sm),
              Flexible(
                fit: FlexFit.loose,
                child: Text(
                  '$progress / $target',
                  style: theme.typography.caption,
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.sm),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (reward > 0)
              FluentPill(
                label: missionOrbs(loc, digits, reward),
                icon: AppIcons.diamond01,
              ),
            if (item.multiplier.isNotEmpty)
              FluentPill(label: item.multiplier, icon: AppIcons.flash),
            if (item.claimed || item.ready)
              FluentPill(
                label: item.claimed ? loc.novaQuestClaimed : loc.novaQuestReady,
                icon: AppIcons.checkmarkCircle01,
                color: theme.success,
              ),
            if (end > 0 && (detail || !item.claimed))
              Text(
                loc.ncEndsAt(
                  DateFormat.yMMMd(loc.localeName)
                      .add_jm()
                      .format(DateTime.fromMillisecondsSinceEpoch(end)),
                ),
                style: theme.typography.caption,
              ),
          ],
        ),
        if (showAction) ...[
          const SizedBox(height: AppSpacing.sm),
          AppButton(
            label: action,
            onPressed: busy ? null : onAction,
            variant: item.ready
                ? AppButtonVariant.primary
                : AppButtonVariant.secondary,
            icon: item.ready ? AppIcons.gift : null,
            expand: true,
          ),
        ],
      ],
    );
  }
}

class MissionCard extends StatelessWidget {
  const MissionCard({
    super.key,
    required this.item,
    required this.state,
    required this.busy,
    required this.onAction,
  });
  final Mission item;
  final MissionState state;
  final bool busy;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppSpacing.md),
    child: NovaQuestCard(
      onTap: busy
          ? null
          : () => AppBottomSheet.show<void>(
              context,
              title: AppLocalizations.of(context).ncLearnMore,
              child: Builder(
                builder: (sheet) => MissionSummary(
                  item: item,
                  state: state,
                  busy: busy,
                  detail: true,
                  onAction: () {
                    Navigator.of(sheet).pop();
                    onAction();
                  },
                ),
              ),
            ),
      child: MissionSummary(
        item: item,
        state: state,
        busy: busy,
        onAction: onAction,
      ),
    ),
  );
}

class RewardReceipt extends StatelessWidget {
  const RewardReceipt({super.key, required this.amount});
  final int amount;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final reduced = NChatTokens.reduceMotion || AppAnimations.disabled(context);
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: reduced ? 1 : .5, end: 1),
              duration: reduced ? Duration.zero : NChatTokens.slow,
              curve: Curves.easeOutBack,
              builder: (_, scale, child) =>
                  Transform.scale(scale: scale, child: child),
              child: AppIcon(
                AppIcons.diamond01,
                color: colors.accent,
                size: AppIconSize.illustration,
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Text(
              amount == 1
                  ? loc.novaQuestEarnedOne
                  : loc.novaQuestEarned(
                      NumberFormat.decimalPattern(loc.localeName)
                          .format(amount),
                    ),
              style: colors.typography.title,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: AppSpacing.md),
            AppButton.primary(
              label: MaterialLocalizations.of(context).okButtonLabel,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}
