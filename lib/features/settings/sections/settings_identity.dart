import 'package:kumaanime/core/auth/models/app_user.dart';
import 'package:kumaanime/core/auth/providers/auth_provider.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/profile/profile_strings.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class SettingsIdentity extends StatelessWidget {
  const SettingsIdentity({
    super.key,
    required this.onTap,
    required this.selected,
  });

  final VoidCallback onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final user = context.select<AuthProvider?, AppUser?>((auth) => auth?.user);
    final social = SocialService.instance;
    return ValueListenableBuilder<UserProfile>(
      valueListenable: social.profileNotifier,
      builder: (context, profile, _) {
        // Social data may still belong to the previous session during restore.
        final current =
            social.isReady && (user == null || user.uid == social.uid);
        final name = current ? social.nickname : user?.resolvedName ?? '';
        final username = current ? profile.username : user?.username ?? '';
        final role = current ? social.subscriberRole : '';
        final title = name.isEmpty ? l.novaSettingsAccount : name;
        return SettingsRow(
          profile: true,
          title: title,
          titleBuilder: (label) => NovaIdentityName(
            uid: current ? social.memberUid : user?.uid,
            size: 20,
            child: label,
          ),
          detail: [
            if (username.isNotEmpty) '@$username' else l.accountManage,
            if (role.isNotEmpty) l.profileSubscription(role),
          ].join(' · '),
          selected: selected,
          leading: TickerMode(
            enabled: !AppAnimations.disabled(context),
            child: FluentAvatar(
              userId: current ? social.uid : user?.uid,
              avatar: current ? social.avatar : user?.avatar ?? '',
              name: title,
              size: 44,
              decorationId: current ? profile.avatarDecorationId : '',
              frameId: current ? profile.avatarFrameId : '',
            ),
          ),
          onTap: onTap,
        );
      },
    );
  }
}
