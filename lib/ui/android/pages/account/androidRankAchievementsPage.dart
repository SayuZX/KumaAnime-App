import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/social/rankSystem.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/account/androidRankingPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';

class AndroidRankAchievementsPage extends StatefulWidget {
  const AndroidRankAchievementsPage({super.key});

  @override
  State<AndroidRankAchievementsPage> createState() =>
      _AndroidRankAchievementsPageState();
}

class _AndroidRankAchievementsPageState
    extends State<AndroidRankAchievementsPage> {
  String _formatDate(DateTime date, AppLocalizations loc) {
    final months = [
      loc.accountMonthJan,
      loc.accountMonthFeb,
      loc.accountMonthMar,
      loc.accountMonthApr,
      loc.accountMonthMay,
      loc.accountMonthJun,
      loc.accountMonthJul,
      loc.accountMonthAug,
      loc.accountMonthSep,
      loc.accountMonthOct,
      loc.accountMonthNov,
      loc.accountMonthDec,
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final social = SocialService.instance;
    final media = MediaQuery.of(context);
    final width = media.size.width - media.padding.horizontal;
    final inset = ((width - 720) / 2).clamp(AppSpacing.gutter(width), double.infinity);

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: CustomScrollView(
        slivers: [
          FluentLargeTitleBar(
            title: loc.rankAchievementsTitle,
            showBack: true,
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset + media.padding.left, AppSpacing.md,
                inset + media.padding.right, media.padding.bottom + AppSpacing.xxl),
            sliver: ListenableBuilder(
              listenable: social.profileNotifier,
              builder: (context, _) {
                final created = social.accountCreatedAt;
                return SliverList.list(
                  children: created == null
                      ? [_emptyState(loc)]
                      : _content(loc, social, created),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyState(AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Center(
        child: Column(
          children: [
            AppIcon(AppIcons.star,
                size: AppIconSize.illustration, color: AppTokens.textSub),
            const SizedBox(height: AppSpacing.md),
            Text(loc.profileBoardEmpty,
                textAlign: TextAlign.center, style: AppTypography.bodySub),
          ],
        ),
      ),
    );
  }

  List<Widget> _content(
    AppLocalizations loc,
    SocialService social,
    DateTime created,
  ) {
    final ageDays = social.accountAgeDays;
    final episodes = social.episodesWatched;
    final timeRank = RankSystem.current(RankSystem.timeRanks, ageDays);
    final timeNext = RankSystem.next(RankSystem.timeRanks, ageDays);
    final activityRank = RankSystem.current(RankSystem.activityRanks, episodes);
    final activityNext = RankSystem.next(RankSystem.activityRanks, episodes);
    final achieved = RankSystem.timeRankAchievedOn(created, ageDays);
    final badges = RankSystem.earnedBadges(
      ageDays: ageDays,
      granted: social.grantedBadges,
    );
    badges.addAll(social.subscriptionBadgeIds.map(RankSystem.subscriptionBadge));

    return [
      AppEntrance(index: 0, child: _rankTile(
        emoji: timeRank.emoji,
        title: timeRank.name,
        subtitle: loc.accountRankAchievedOn(_formatDate(achieved, loc)),
        progress: RankSystem.progress(RankSystem.timeRanks, ageDays),
        footer: timeNext != null
            ? loc.accountRankTimeNext(
                timeNext.emoji, timeNext.name, timeNext.threshold - ageDays)
            : loc.accountRankTimeMax,
      )),
      const SizedBox(height: AppSpacing.md),
      AppEntrance(index: 1, child: _rankTile(
        emoji: activityRank.emoji,
        title: activityRank.name,
        subtitle: loc.accountEpisodesWatched(episodes),
        progress: RankSystem.progress(RankSystem.activityRanks, episodes),
        footer: activityNext != null
            ? loc.accountRankActivityNext(activityNext.emoji,
                activityNext.name, activityNext.threshold - episodes)
            : loc.accountRankActivityMax,
      )),
      FluentOverline(loc.accountBadge, padding: const EdgeInsets.fromLTRB(4, 16, 4, 8)),
      if (badges.isEmpty)
        AppSurface(
          padding: const EdgeInsets.all(16),
          child: Text(loc.profileBoardEmpty, style: AppTypography.bodySub),
        )
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: badges
              .map((badge) => FluentPill(label: '${badge.emoji} ${badge.label(loc)}'))
              .toList(),
        ),
      const SizedBox(height: 24),
      AppButton.secondary(
        label: loc.rankingViewLeaderboard,
        icon: AppIcons.star,
        expand: true,
        onPressed: () =>
            AndroidRoutes.push(context, const AndroidRankingPage()),
      ),
    ];
  }

  Widget _rankTile({
    required String emoji,
    required String title,
    required String subtitle,
    required double progress,
    required String footer,
  }) {
    return AppSurface(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(emoji, style: const TextStyle(fontSize: 30)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title,
                        style: AppTypography.bodyStrong.copyWith(fontSize: 18)),
                    const SizedBox(height: 2),
                    Text(subtitle, style: AppTypography.caption),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: AppAnimations.disabled(context) ? Duration.zero : AppAnimations.slow,
            curve: AppAnimations.curve,
            builder: (context, value, _) => FluentProgressBar(value: value, height: 6),
          ),
          const SizedBox(height: 8),
          Text(footer, style: AppTypography.caption),
        ],
      ),
    );
  }
}
