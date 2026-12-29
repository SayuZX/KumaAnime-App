import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/social/rankSystem.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/settings/widgets/avatar_decoration_tile.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileEffects.dart';
import 'package:kumaanime/ui/pages/settingPages/profileSummary.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/ui/pages/settingPages/editProfile.dart';
import 'package:material_ui/material_ui.dart';

class AccountSetting extends StatefulWidget {
  final bool embedded;
  const AccountSetting({super.key, this.embedded = false});

  @override
  State<AccountSetting> createState() => _AccountSettingState();
}

class _AccountSettingState extends State<AccountSetting> {
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final content = buildFluentSettingsBody(
      child: ListView(
        padding: widget.embedded
            ? EdgeInsets.zero
            : pagePadding(context, bottom: true),
        children: [
          if (!widget.embedded)
            settingPagesTitleHeader(context, loc.accountTitle),
          Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: ValueListenableBuilder<UserProfile>(
              valueListenable: SocialService.instance.profileNotifier,
              builder: (context, profile, _) {
                final social = SocialService.instance;
                if (!social.isReady) return const AccountPageSkeleton();
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    FluentOverline(
                      loc.accountCommunityProfile,
                      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                    ),
                    AppEntrance(
                      index: 0,
                      child: ProfileSummary(
                        profile: profile,
                        userId: social.uid,
                        name: social.nickname,
                        avatar: social.avatar,
                        detail: loc.accountNameShownHint,
                        action: AppIconButton(
                          icon: AppIcons.edit02,
                          tooltip: loc.accountEditProfile,
                          onPressed: () async {
                            await Navigator.of(context).push(
                              MaterialPageRoute<bool>(
                                builder: (_) => const EditProfilePage(),
                              ),
                            );
                            if (mounted) setState(() {});
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    const AppSurface(child: AvatarDecorationTile()),
                    _rankSection(),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
    final social = SocialService.instance;
    final decorated = ValueListenableBuilder<UserProfile>(
      valueListenable: social.profileNotifier,
      child: content,
      builder: (_, profile, child) => ProfileEffectOverlay(
        uid: social.uid,
        settings: profile.profileEffect,
        child: child!,
      ),
    );
    if (widget.embedded) return decorated;
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: decorated,
    );
  }

  Widget _rankSection() {
    final loc = AppLocalizations.of(context);
    final social = SocialService.instance;
    if (!social.isReady || social.accountCreatedAt == null)
      return const SizedBox.shrink();

    final ageDays = social.accountAgeDays;
    final episodes = social.episodesWatched;

    final timeRank = RankSystem.current(RankSystem.timeRanks, ageDays);
    final timeNext = RankSystem.next(RankSystem.timeRanks, ageDays);
    final activityRank = RankSystem.current(RankSystem.activityRanks, episodes);
    final activityNext = RankSystem.next(RankSystem.activityRanks, episodes);
    final achieved = RankSystem.timeRankAchievedOn(
      social.accountCreatedAt!,
      ageDays,
    );
    final badges = RankSystem.earnedBadges(
      ageDays: ageDays,
      granted: social.grantedBadges,
    )..addAll(social.subscriptionBadgeIds.map(RankSystem.subscriptionBadge));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(
          loc.accountRankTitle,
          padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
        ),
        _rankTile(
          emoji: timeRank.emoji,
          title: timeRank.name,
          subtitle: loc.accountRankAchievedOn(_formatDate(achieved, loc)),
          progress: RankSystem.progress(RankSystem.timeRanks, ageDays),
          footer: timeNext != null
              ? loc.accountRankTimeNext(
                  timeNext.emoji,
                  timeNext.name,
                  timeNext.threshold - ageDays,
                )
              : loc.accountRankTimeMax,
        ),
        const SizedBox(height: 14),
        _rankTile(
          emoji: activityRank.emoji,
          title: activityRank.name,
          subtitle: loc.accountEpisodesWatched(episodes),
          progress: RankSystem.progress(RankSystem.activityRanks, episodes),
          footer: activityNext != null
              ? loc.accountRankActivityNext(
                  activityNext.emoji,
                  activityNext.name,
                  activityNext.threshold - episodes,
                )
              : loc.accountRankActivityMax,
        ),
        if (badges.isNotEmpty) ...[
          FluentOverline(
            loc.accountBadge,
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              for (final badge in badges)
                FluentPill(label: '${badge.emoji} ${badge.label(loc)}'),
            ],
          ),
        ],
      ],
    );
  }

  Widget _rankTile({
    required String emoji,
    required String title,
    required String subtitle,
    required double progress,
    required String footer,
  }) {
    return AppSurface(
      padding: const EdgeInsets.all(AppSpacing.lg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(emoji, style: AppTypography.title),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: AppTypography.subtitle),
                    Text(subtitle, style: AppTypography.caption),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),
          FluentProgressBar(value: progress, height: 6),
          const SizedBox(height: AppSpacing.sm),
          Text(footer, style: AppTypography.caption),
        ],
      ),
    );
  }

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
    return "${date.day} ${months[date.month - 1]} ${date.year}";
  }
}
