import 'dart:math' as math;

import 'package:intl/intl.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userIdentity.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanWidgets.dart'
    show ClanRolePill, clanRoleColor, clanRoleIcon, clanRoleLabel;
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart'
    show NChatWallpaper;
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:material_ui/material_ui.dart';

enum MemberPlacement {
  groupChat,
  clanChat,
  groupMembers,
  clanMembers,
  leaderboard,
}

/// A sender's name occupies its own horizontal strip. The message surface is
/// deliberately not a descendant, even for edge-to-edge photos and stickers.
class MemberIdentity extends StatelessWidget {
  const MemberIdentity.chat({
    super.key,
    required this.uid,
    required this.name,
    required this.chatEntryId,
    required this.verified,
    required this.clanTag,
    required this.mine,
    this.clanRole,
    this.color,
    this.role,
  }) : _row = null,
       _preview = null;

  const MemberIdentity.row({
    super.key,
    required this.uid,
    required this.name,
    required this.verified,
    required this.clanTag,
    required Widget avatar,
    required String subtitle,
    int level = 0,
    int? rank,
    this.role,
  }) : _row = (avatar: avatar, subtitle: subtitle, level: level, rank: rank),
       chatEntryId = null,
       clanRole = null,
       mine = false,
       color = null,
       _preview = null;

  factory MemberIdentity.preview({
    Key? key,
    String? uid,
    required UserProfile profile,
    required Map<String, dynamic> document,
    required String avatarId,
    required String nameplateId,
    required bool animate,
    required MemberPlacement placement,
    Object? playId,
    int? rank,
    int? contribution,
  }) {
    final member = UserLevel.fromMap(
      uid ?? UserRead.str(document, 'uid'),
      document,
    );
    return MemberIdentity._draft(
      key: key,
      uid: member.uid,
      name: profile.resolvedName,
      verified: UserIdentity.isVerified(document),
      clanTag: member.clanTag,
      clanRole:
          placement == MemberPlacement.clanChat ||
              placement == MemberPlacement.clanMembers
          ? member.clanRole
          : null,
      preview: (
        profile: profile,
        avatarId: avatarId,
        plate: nameplateId,
        animate: animate,
        playId: playId,
        placement: placement,
        rank: placement == MemberPlacement.leaderboard ? rank : null,
        contribution: placement == MemberPlacement.leaderboard
            ? contribution
            : null,
        level: member.level,
      ),
    );
  }

  const MemberIdentity._draft({
    super.key,
    required this.uid,
    required this.name,
    required this.verified,
    required this.clanTag,
    required this.clanRole,
    required _Preview preview,
  }) : _preview = preview,
       _row = null,
       mine = false,
       color = null,
       chatEntryId = null,
       role = null;

  final String uid, name, clanTag;
  final ClanMemberRole? clanRole;
  final String? chatEntryId;
  final bool verified, mine;
  final Color? color;
  final Widget? role;
  final _Preview? _preview;
  final _MemberRow? _row;

  Widget _plate(Widget child) {
    final preview = _preview;
    final chat = chatEntryId != null ||
        preview?.placement == MemberPlacement.groupChat ||
        preview?.placement == MemberPlacement.clanChat;
    final height = chat
        ? AppSpacing.buttonCompact - AppSpacing.xs * 2
        : AppSpacing.largeGap;
    if (preview != null) {
      return NovaNameplate.preview(
        previewId: preview.plate,
        stripHeight: height,
        animate: preview.animate,
        playId: preview.playId,
        loadingIndicator: const SizedBox.square(
          dimension: 18,
          child: CircularProgressIndicator(strokeWidth: 2),
        ),
        child: child,
      );
    }
    return NovaNameplate(
      uid: uid,
      stripHeight: height,
      inChat: chat,
      animate: chat,
      chatEntryId: chatEntryId,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    if (preview == null) {
      final row = _row;
      return row == null ? _header(context) : _member(context, row);
    }
    final chat =
        preview.placement == MemberPlacement.groupChat ||
        preview.placement == MemberPlacement.clanChat;
    final profile = preview.profile;
    final avatar = FluentAvatar(
      avatar: profile.avatar,
      name: name,
      size: chat ? NChatLook.of(context).avatarSize : AppSpacing.buttonHeight,
      draftPhoto: true,
      previewDecorationId: preview.avatarId,
      frameId: profile.frame,
      inChat: chat,
    );
    if (chat) {
      return Row(
        children: [
          avatar,
          const SizedBox(width: AppSpacing.sm),
          Expanded(child: _header(context)),
        ],
      );
    }
    return _member(context, (
      avatar: avatar,
      subtitle: preview.contribution != null
          ? AppLocalizations.of(context).clanContribution(preview.contribution!)
          : profile.username.isEmpty
          ? ''
          : '@${profile.username}',
      level: preview.level,
      rank: preview.rank,
    ));
  }

  Widget _header(BuildContext context) {
    final look = NChatLook.of(context);
    final plain =
        NChatWallpaper.ids.contains(look.paperId) &&
        look.paper<int>('pattern') <= 10 &&
        look.paper<int>('brightness') == 100 &&
        look.paper<int>('dim') == 0;
    final surface = plain ? look.background : look.surface;
    final ink = color ?? look.accent;
    final a = surface.computeLuminance() + .05;
    final b = ink.computeLuminance() + .05;
    final contrast = math.max(a, b) / math.min(a, b);
    final title = _plate(
      NovaIdentityName(
        uid: uid,
        verified: verified,
        size: 16,
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: look.colors.typography.caption.copyWith(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: contrast >= (look.highContrast ? 7 : 4.5)
                ? ink
                : AppColors.foreground(surface),
          ),
        ),
      ),
    );
    final strip = ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppSpacing.buttonCompact,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final narrow =
                  box.maxWidth <
                  MediaQuery.textScalerOf(context).scale(13) * 16;
              final tag = clanTag.isEmpty ? null : NChatClanTag(tag: clanTag);
              final mark = switch (clanRole) {
                null || ClanMemberRole.member => role,
                final value => Tooltip(
                  message: clanRoleLabel(AppLocalizations.of(context), value),
                  child: AppIcon(
                    clanRoleIcon(value),
                    size: AppIconSize.sm,
                    color: clanRoleColor(context, value),
                  ),
                ),
              };
              return narrow && (mark != null || tag != null)
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: mine
                          ? CrossAxisAlignment.end
                          : CrossAxisAlignment.start,
                      spacing: AppSpacing.xs,
                      children: [
                        title,
                        Wrap(
                          spacing: AppSpacing.xs,
                          runSpacing: AppSpacing.xs,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [?tag, ?mark],
                        ),
                      ],
                    )
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: mine
                          ? MainAxisAlignment.end
                          : MainAxisAlignment.start,
                      spacing: AppSpacing.xs,
                      children: [
                        Flexible(child: title),
                        if (tag != null)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth * .25,
                            ),
                            child: tag,
                          ),
                        if (mark != null)
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth * .32,
                            ),
                            child: mark,
                          ),
                      ],
                    );
            },
          ),
        ),
    );
    if (plain) return strip;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: look.surface.withValues(
          alpha: look.highContrast || look.opaque ? 1 : .88,
        ),
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: strip,
    );
  }

  Widget _member(BuildContext context, _MemberRow row) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      child: Row(
        children: [
          if (row.rank case final rank? when rank > 0) ...[
            ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: AppSpacing.touchTarget,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '#${NumberFormat.decimalPattern(loc.localeName).format(rank)}',
                  style: colors.typography.bodyStrong.copyWith(
                    color: rank == 1 ? colors.warning : colors.textSub,
                  ),
                ),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
          ],
          row.avatar,
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: MemberLabel(
              decorateName: _plate,
              uid: uid,
              name: name,
              verified: verified,
              clanTag: clanTag,
              subtitle: row.subtitle,
              level: row.level,
              ranked:
                  row.rank != null ||
                  _preview?.placement == MemberPlacement.leaderboard,
              role: clanRole == null ? role : ClanRolePill(role: clanRole!),
            ),
          ),
        ],
      ),
    );
  }
}

typedef _MemberRow = ({Widget avatar, String subtitle, int level, int? rank});

typedef _Preview = ({
  UserProfile profile,
  String avatarId,
  String plate,
  bool animate,
  Object? playId,
  MemberPlacement placement,
  int? rank,
  int? contribution,
  int level,
});

/// Keep the handle, level and clan readable even when role controls use the
/// trailing edge. Badge selection is always resolved by account, not message.
class MemberLabel extends StatelessWidget {
  const MemberLabel({
    super.key,
    required this.uid,
    required this.name,
    required this.verified,
    required this.clanTag,
    required this.subtitle,
    this.decorateName,
    this.ranked = false,
    this.level = 0,
    this.role,
  });

  final String uid, name, clanTag, subtitle;
  final bool verified, ranked;
  final Widget Function(Widget name)? decorateName;
  final int level;
  final Widget? role;

  @override
  Widget build(BuildContext context) {
    final type = context.appColors.typography;
    final label = NovaIdentityName(
      uid: uid,
      verified: verified,
      size: ranked ? 24 : 18,
      child: Text(
        name,
        style: type.bodyStrong,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpacing.xs,
      children: [
        decorateName?.call(label) ?? NovaNameplate(
          uid: uid,
          stripHeight: AppSpacing.largeGap,
          child: label,
        ),
        if (subtitle.isNotEmpty ||
            clanTag.isNotEmpty ||
            level > 0 ||
            role != null)
          Wrap(
            spacing: AppSpacing.itemTight,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (subtitle.isNotEmpty)
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.bodySub,
                ),
              if (level > 0)
                Text(
                  AppLocalizations.of(context).ncLevel(level),
                  style: type.caption,
                ),
              if (clanTag.isNotEmpty) NChatClanTag(tag: clanTag),
              ?role,
            ],
          ),
      ],
    );
  }
}
