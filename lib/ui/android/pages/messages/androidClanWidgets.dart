import 'package:hugeicons/hugeicons.dart' show HugeIcons;
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/auth/services/roleGate.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';

String clanErrorText(AppLocalizations loc, Object error) {
  switch (ClanService.reasonOf(error)) {
    case 'login_required':
    case 'sign_in_required':
      return loc.clanErrLoginRequired;
    case 'not_leader':
      return loc.clanErrNotLeader;
    case 'not_officer':
      return loc.clanErrNotOfficer;
    case 'cannot_kick_role':
      return loc.clanErrCannotKick;
    case 'clan_closed':
      return loc.clanErrClosed;
    case 'already_in_clan':
      return loc.clanErrAlreadyInClan;
    case 'not_in_clan':
      return loc.clanErrNotInClan;
    case 'insufficient_orbs':
      return loc.clanErrInsufficientOrbs;
    case 'create_cooldown':
      return loc.clanErrCreateCooldown;
    case 'kick_cooldown':
      return loc.clanErrKickCooldown;
    case 'clan_full':
      return loc.clanErrFull;
    case 'invite_required':
      return loc.clanErrInviteRequired;
    case 'invite_restricted':
      return loc.clanInviteRestricted;
    case 'invite_expired':
      return loc.clanErrInviteExpired;
    case 'invite_invalid':
      return loc.clanErrInviteInvalid;
    case 'target_in_clan':
      return loc.clanErrTargetInClan;
    case 'target_not_signed_in':
      return loc.clanErrTargetGuest;
    case 'request_limit':
      return loc.clanErrRequestLimit;
    case 'request_not_found':
      return loc.clanErrRequestGone;
    case 'member_not_found':
      return loc.clanErrMemberGone;
    case 'clan_not_found':
      return loc.clanErrClanGone;
    case 'name_invalid':
      return loc.clanErrNameInvalid;
    case 'name_reserved':
      return loc.clanErrNameReserved;
    case 'name_taken':
      return loc.clanErrNameTaken;
    case 'tag_invalid':
      return loc.clanErrTagInvalid;
    case 'tag_reserved':
      return loc.clanErrTagReserved;
    case 'tag_taken':
      return loc.clanErrTagTaken;
    case 'name_inappropriate':
    case 'tag_inappropriate':
    case 'description_inappropriate':
      return loc.clanErrInappropriate;
    case 'motto_too_long':
      return loc.localeName.startsWith('id')
          ? 'Moto klan maksimal 100 karakter.'
          : 'The clan motto can have up to 100 characters.';
    case 'description_too_long':
      return loc.clanErrDescriptionLong;
    case 'url_invalid':
      return loc.clanErrImage;
    case 'conflict_retry':
    case 'busy_try_again':
      return loc.clanErrConflict;
    default:
      return loc.clanErrGeneric;
  }
}

String clanNameIssueText(
  AppLocalizations loc,
  ClanNameIssue issue, {
  required bool tag,
}) {
  switch (issue) {
    case ClanNameIssue.invalid:
      return tag ? loc.clanErrTagInvalid : loc.clanErrNameInvalid;
    case ClanNameIssue.reserved:
      return tag ? loc.clanErrTagReserved : loc.clanErrNameReserved;
    case ClanNameIssue.inappropriate:
      return loc.clanErrInappropriate;
    case ClanNameIssue.taken:
      return tag ? loc.clanErrTagTaken : loc.clanErrNameTaken;
  }
}

void clanShowError(AppLocalizations loc, Object error) {
  AppNotification.error(clanErrorText(loc, error));
}

String clanRoleLabel(AppLocalizations loc, ClanMemberRole role) =>
    switch (role) {
      ClanMemberRole.leader => loc.clanRoleLeader,
      ClanMemberRole.viceLeader =>
        loc.localeName.startsWith('id') ? 'Wakil Ketua' : 'Vice Leader',
      ClanMemberRole.officer => loc.clanRoleOfficer,
      ClanMemberRole.member => loc.clanRoleMember,
    };

Color clanRoleColor(BuildContext context, ClanMemberRole role) {
  final palette = context.appColors;
  return switch (role) {
    ClanMemberRole.leader => palette.warning,
    ClanMemberRole.viceLeader || ClanMemberRole.officer => palette.accent,
    ClanMemberRole.member => palette.textSub,
  };
}

HugeIconData clanRoleIcon(ClanMemberRole role) => switch (role) {
  ClanMemberRole.leader => AppIcons.crown,
  ClanMemberRole.viceLeader => AppIcons.shieldKey,
  ClanMemberRole.officer => AppIcons.shield01,
  ClanMemberRole.member => AppIcons.user,
};

String clanPrivacyLabel(AppLocalizations loc, ClanPrivacy privacy) =>
    switch (privacy) {
      ClanPrivacy.public => loc.clanPrivacyPublic,
      ClanPrivacy.invite => loc.clanPrivacyInvite,
      ClanPrivacy.closed => loc.clanPrivacyClosed,
    };

String clanPrivacyDescription(AppLocalizations loc, ClanPrivacy privacy) =>
    switch (privacy) {
      ClanPrivacy.public => loc.clanPrivacyPublicDesc,
      ClanPrivacy.invite => loc.clanPrivacyInviteDesc,
      ClanPrivacy.closed => loc.clanPrivacyClosedDesc,
    };

HugeIconData clanPrivacyIcon(ClanPrivacy privacy) => switch (privacy) {
  ClanPrivacy.public => AppIcons.globe02,
  ClanPrivacy.invite => AppIcons.ticket01,
  ClanPrivacy.closed => AppIcons.squareLock02,
};

String clanFormatDate(BuildContext context, DateTime date) {
  final locale = Localizations.localeOf(context).toLanguageTag();
  return DateFormat('d MMM yyyy, HH:mm', locale).format(date.toLocal());
}

Future<bool> clanIsModerator() async {
  final role = nchatNormalizeRole(await RoleGate.instance.fetchRole());
  return const {
    'founder',
    'owner',
    'admin',
    'developer',
    'moderator',
  }.contains(role);
}

class ClanRetry extends StatelessWidget {
  const ClanRetry({super.key, required this.onRetry});
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Center(
    child: AppButton.secondary(
      icon: AppIcons.refresh,
      label: Localizations.localeOf(context).languageCode == 'id'
          ? 'Coba lagi'
          : 'Try again',
      onPressed: onRetry,
    ),
  );
}

class ClanRolePill extends StatelessWidget {
  const ClanRolePill({super.key, required this.role});

  final ClanMemberRole role;

  @override
  Widget build(BuildContext context) {
    return FluentPill(
      label: clanRoleLabel(AppLocalizations.of(context), role),
      icon: clanRoleIcon(role),
      color: clanRoleColor(context, role),
    );
  }
}

const _emblems = <String, HugeIconData>{
  'sun': HugeIcons.strokeRoundedSun01,
  'moon': HugeIcons.strokeRoundedMoon,
  'peak': HugeIcons.strokeRoundedMountain,
  'star': AppIcons.star,
};

String _emblemLabel(bool id, String key) => switch (key) {
  'sun' => id ? 'Matahari' : 'Sun',
  'moon' => id ? 'Bulan' : 'Moon',
  'peak' => id ? 'Puncak' : 'Peak',
  _ => id ? 'Bintang' : 'Star',
};

class ClanIdentityFields extends StatelessWidget {
  const ClanIdentityFields({
    super.key,
    required this.motto,
    required this.emblem,
    required this.onChanged,
  });

  final TextEditingController motto;
  final String emblem;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final id = Localizations.localeOf(context).languageCode == 'id';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(
          id ? 'Lambang klan' : 'Clan emblem',
          padding: const EdgeInsets.only(bottom: AppSpacing.xs),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            for (final entry in _emblems.entries)
              AppIconButton(
                icon: entry.value,
                filled: entry.key == emblem,
                isSelected: entry.key == emblem,
                size: 48,
                tooltip: _emblemLabel(id, entry.key),
                onPressed: () => onChanged(entry.key),
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppTextField(
          controller: motto,
          label: id ? 'Moto klan' : 'Clan motto',
          hint: id ? 'Semboyan singkat klanmu' : 'What your clan stands for',
          maxLength: 100,
        ),
      ],
    );
  }
}

class ClanPrivacySelector extends StatelessWidget {
  const ClanPrivacySelector({
    super.key,
    required this.value,
    required this.onChanged,
  });

  final ClanPrivacy value;
  final ValueChanged<ClanPrivacy> onChanged;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentSegmented<ClanPrivacy>(
          values: ClanPrivacy.values,
          selected: value,
          margin: EdgeInsets.zero,
          labelOf: (p) => clanPrivacyLabel(loc, p),
          iconOf: clanPrivacyIcon,
          onChanged: onChanged,
        ),
        const SizedBox(height: AppSpacing.sm),
        Text(
          clanPrivacyDescription(loc, value),
          style: context.appColors.typography.caption,
        ),
      ],
    );
  }
}

/// Banner, icon, name, tag, level and XP progress for a clan.
class ClanHeaderCard extends StatelessWidget {
  const ClanHeaderCard({super.key, required this.clan, required this.config});

  final Clan clan;
  final ClanConfig config;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final level = config.levelFor(clan.totalXp);
    final banner = fluentImageProvider(clan.bannerUrl);
    return AppSurface(
      radius: AppRadius.lg,
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: banner == null ? 68 : 112,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (banner != null)
                  ClipRRect(
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(AppRadius.lg),
                    ),
                    child: Container(
                      height: 84,
                      width: double.infinity,
                      color: palette.accentSoft,
                      child: Image(
                        image: banner,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox.shrink(),
                      ),
                    ),
                  ),
                Positioned(
                  left: AppSpacing.lg,
                  bottom: 0,
                  child: FluentAvatar(
                    avatar: clan.iconUrl,
                    name: clan.name,
                    size: 56,
                    ring: palette.layer,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.lg,
              AppSpacing.sm,
              AppSpacing.lg,
              AppSpacing.lg,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (_emblems[clan.emblem] case final icon?) ...[
                      Tooltip(
                        message: _emblemLabel(
                          loc.localeName.startsWith('id'),
                          clan.emblem,
                        ),
                        child: AppIcon(
                          icon,
                          size: AppIconSize.md,
                          color: palette.accent,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                    ],
                    Flexible(
                      child: Text(
                        clan.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: palette.typography.title,
                      ),
                    ),
                    if (clan.tag.isNotEmpty) ...[
                      const SizedBox(width: AppSpacing.sm),
                      NChatClanTag(tag: clan.tag, size: 13),
                    ],
                  ],
                ),
                if (clan.motto.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.xs),
                  Text(clan.motto, style: palette.typography.bodySub),
                ],
                const SizedBox(height: AppSpacing.sm),
                Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    FluentPill(
                      label: loc.clanLevelLabel(level),
                      icon: AppIcons.star,
                      color: palette.accent,
                    ),
                    FluentPill(
                      label: loc.clanMembersCapacity(
                        clan.memberCount,
                        config.capacityFor(clan.totalXp),
                      ),
                      icon: AppIcons.userGroup,
                    ),
                    FluentPill(
                      label:
                          '${loc.localeName.startsWith('id') ? 'Reputasi' : 'Reputation'} ${clan.reputation}',
                      icon: AppIcons.award01,
                    ),
                    FluentPill(
                      label: clanPrivacyLabel(loc, clan.privacy),
                      icon: clanPrivacyIcon(clan.privacy),
                    ),
                  ],
                ),
                if (clan.description.isNotEmpty) ...[
                  const SizedBox(height: AppSpacing.md),
                  Text(clan.description, style: palette.typography.body),
                ],
                const SizedBox(height: AppSpacing.md),
                FluentProgressBar(
                  value: config.levelProgress(clan.totalXp),
                  height: 6,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  loc.clanNextLevelXp(
                    clan.totalXp,
                    config.xpForLevel(level + 1),
                  ),
                  style: palette.typography.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One clan row for leaderboards and search results.
class ClanListTile extends StatelessWidget {
  const ClanListTile({
    super.key,
    required this.clan,
    required this.config,
    this.rank,
    this.onTap,
  });

  final Clan clan;
  final ClanConfig config;
  final int? rank;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final rankColor = switch (rank) {
      1 => palette.warning,
      3 => palette.accent,
      _ => palette.textSub,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.sm),
      child: AppSurface(
        radius: AppRadius.lg,
        padding: EdgeInsets.zero,
        child: FluentTile(
          onTap: onTap,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (rank != null) ...[
                SizedBox(
                  width: 28,
                  child: Text(
                    '#$rank',
                    textAlign: TextAlign.center,
                    style: palette.typography.bodyStrong.copyWith(
                      color: rankColor,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
              ],
              FluentAvatar(avatar: clan.iconUrl, name: clan.name, size: 40),
            ],
          ),
          title: clan.tag.isEmpty ? clan.name : '${clan.name}  [${clan.tag}]',
          description:
              '${loc.clanLevelLabel(config.levelFor(clan.totalXp))} · '
              '${loc.clanMembersCapacity(clan.memberCount, config.capacityFor(clan.totalXp))}',
          trailing: Text(
            loc.clanTotalXp(clan.totalXp),
            style: palette.typography.bodyStrong.copyWith(
              color: palette.accent,
            ),
          ),
        ),
      ),
    );
  }
}
