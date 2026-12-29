import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/auth/models/user_badge.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/badges/badge_chip.dart';

import 'profileAppearance.dart';

class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key});

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    final user = context.watch<AuthProvider>().user;
    final loc = AppLocalizations.of(context);
    return ValueListenableBuilder<UserProfile>(
      valueListenable: social.profileNotifier,
      builder: (context, profile, _) {
        if (user == null || !social.isReady || user.uid != social.uid)
          return const Center(child: AppLoading());
        final joined = DateFormat.yMMMM(loc.localeName)
            .format(social.accountCreatedAt ?? user.createdAt);
        final badges = UserBadge.fromList(profile.badges);
        return NovaProfileCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FluentAvatar(
                userId: user.uid,
                onProfile: true,
                avatar: profile.avatar,
                name: social.nickname,
                size: 80,
                decorationId: profile.avatarDecorationId,
                frameId: profile.avatarFrameId,
              ),
              const SizedBox(width: AppSpacing.lg),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ProfileDisplayName(profile: profile, name: social.nickname),
                    Text(
                      '${loc.accountJoined} $joined',
                      style: context.appColors.typography.caption,
                    ),
                    if (badges.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.md),
                        child: Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final badge in badges) BadgeChip(badge: badge),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
