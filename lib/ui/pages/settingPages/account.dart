import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/profile/badge_collection_tile.dart';
import 'package:kumaanime/features/progression/progression.dart';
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
                    if (social.memberUid case final owner?) ...[
                      const BadgeCollectionTile(),
                      ProfileProgress(repository: ProgressionRepository(owner), uid: owner, name: social.nickname),
                    ],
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
}
