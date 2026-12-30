import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show NovaMemberException;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/badges/badges.dart';
import 'package:kumaanime/features/content/browse/discovery.dart';
import 'package:kumaanime/features/nchat/quests/mission_center.dart';
import 'package:kumaanime/features/nchat/quests/mission_routes.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/pages/music/musicPage.dart';
import 'package:material_ui/material_ui.dart';

import 'badge_destinations.dart';
import 'progress_report.dart';
import 'progress_state.dart';
import 'progress_text.dart';
import 'progression_controller.dart';
import 'reward_reveal.dart';

class AchievementDetail extends StatefulWidget {
  const AchievementDetail({
    super.key,
    required this.controller,
    required this.item,
    this.achievement = false,
    this.celebrate = false,
  });
  final ProgressionController controller;
  final ProgressItem item;
  final bool achievement, celebrate;

  @override
  State<AchievementDetail> createState() => _AchievementDetailState();
}

class _AchievementDetailState extends State<AchievementDetail> {
  bool _claiming = false, _revealed = false;

  Future<void> _claim(ProgressItem item) async {
    setState(() => _claiming = true);
    final ok = await widget.controller.claim(item);
    if (!mounted) return;
    setState(() {
      _claiming = false;
      _revealed = ok;
    });
  }

  Future<void> _go(String destination) async {
    try {
      switch (destination) {
        case 'event' || 'seasonal':
          await AndroidRoutes.push<void>(
            context,
            BadgeCollectionPage(
              showEvents: destination == 'event',
              showMissions: destination == 'seasonal',
            ),
          );
        case 'daily' || 'weekly' || 'monthly':
          await AndroidRoutes.push<void>(context, const MissionCenter());
        case 'anime' || 'movie' || 'manga':
          await AndroidRoutes.push<void>(
            context,
            NovaContentPage(kind: destination),
          );
        case 'music':
          await AndroidRoutes.push<void>(
            context,
            Scaffold(
              appBar: FluentAppBar(
                title: AppLocalizations.of(context).navMusic,
              ),
              body: const SafeArea(top: false, child: MusicPage()),
            ),
          );
        default:
          await openMission(context, destination, widget.controller.uid);
      }
      if (mounted) await widget.controller.refresh();
    } on Exception {
      if (mounted)
        AppNotification.error(AppLocalizations.of(context).novaQuestUnable);
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final loc = AppLocalizations.of(context);
    final type = context.appColors.typography;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        final item = state?.itemByKey(widget.item.key);
        if (item == null || state == null) {
          return NovaFeedback(
            message: controller.denied ? loc.spHidden : loc.novaQuestExpired,
            actionLabel: MaterialLocalizations.of(context).closeButtonLabel,
            onAction: () => Navigator.pop(context),
          );
        }
        final pinned = state.pinned.contains(item.id);
        final destination = switch (item.category) {
          'clan' ||
          'community' ||
          'world' ||
          'anime' ||
          'movie' ||
          'manga' ||
          'music' ||
          'daily' ||
          'weekly' ||
          'monthly' ||
          'event' ||
          'seasonal' => item.category,
          'social' => 'chat',
          _ => null,
        };
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpacing.sm,
          children: [
            NovaRewardReveal(
              key: ValueKey(_revealed),
              item: item,
              celebrate: _revealed || widget.celebrate,
              shareable: widget.achievement,
            ),
            if (item.resetAt > 0)
              Text(
                loc.ncEndsAt(loc.dateAt(item.resetAt, time: true)),
                style: type.bodySub,
                textAlign: TextAlign.center,
              ),
            if (controller.error case NovaMemberException(
              message: 'progression_expired' || 'progression_locked',
            ))
              NovaFeedback(
                message: loc.offerChanged,
                actionLabel: loc.retry,
                onAction: controller.refresh,
                compact: true,
              )
            else if (controller.error case NovaMemberException(
              message: 'daily_xp_limit',
            ))
              NovaFeedback(
                message: loc.dailyLimit,
                actionLabel: loc.retry,
                onAction: controller.refresh,
                compact: true,
              )
            else if (controller.error case final error?)
              NovaErrorState(
                error: error,
                onRetry: controller.refresh,
                compact: true,
                fallback: loc.novaQuestClaimError,
              )
            else if (item.completed &&
                !item.claimed &&
                !item.claimable &&
                item.reward.xp > 0)
              Text(loc.dailyLimit, style: type.bodySub),
            if (item.claimable)
              AppButton.primary(
                label: loc.ncClaim,
                icon: AppIcons.gift,
                loading: _claiming,
                onPressed: controller.busy ? null : () => _claim(item),
              ),
            if (item.claimed) ...[
              Text(
                loc.novaQuestClaimed,
                textAlign: TextAlign.center,
                style: type.bodyStrong,
              ),
              if (item.reward.cosmetic.isNotEmpty)
                AppButton.secondary(
                  label: loc.collection,
                  onPressed: () => openRewardCollection(context, item.reward),
                ),
            ],
            if (item.claimed && item.reward.badge.isNotEmpty)
              BadgeDestinations(collectionOnly: true, onReturn: controller.refresh),
            if (widget.achievement && item.completed)
              if (!pinned && state.pinned.length == ProgressState.maxPins)
                Text(loc.pinHint, style: type.bodySub)
              else
                AppButton.secondary(
                  label: pinned ? loc.unpin : loc.pin,
                  icon: pinned ? AppIcons.pinOff : AppIcons.pin,
                  onPressed: controller.busy
                      ? null
                      : () {
                          controller.showcase([
                            for (final id in state.pinned)
                              if (id != item.id) id,
                            if (!pinned) item.id,
                          ], state.privacy);
                        },
                ),
            if (!item.completed && destination != null)
              AppButton.secondary(
                label: loc.novaQuestOpen,
                onPressed: () => _go(destination),
              ),
            AppButton.text(
              label: MaterialLocalizations.of(context).closeButtonLabel,
              onPressed: () => Navigator.pop(context),
            ),
          ],
        );
      },
    );
  }
}
