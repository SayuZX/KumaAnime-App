import 'package:intl/intl.dart';
import 'package:kumaanime/core/social/clanModels.dart';
import 'package:kumaanime/core/social/clanService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/chat/widgets/message_bubble_surface.dart';
import 'package:kumaanime/features/nchat/settings/appearance/appearance.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/member_identity.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import '../animation/cosmetic_art.dart';
import 'nova_avatar_decoration.dart';

/// The catalog only decodes thumbnails. A live preview uses the same profile
/// or member renderer as the destination rather than scaling up a card.
class NovaCosmeticPreview extends StatelessWidget {
  const NovaCosmeticPreview({
    super.key,
    required this.item,
    required this.imageUrl,
    required this.name,
  });

  final DecorationProduct item;
  final String imageUrl, name;

  @override
  Widget build(BuildContext context) {
    if (item.slot != DecorationSlot.avatar) {
      return CosmeticArt(item: item.remote!, thumbnail: true);
    }
    return LayoutBuilder(
      builder: (context, bounds) {
        final size = bounds.biggest.shortestSide * .86;
        return Center(
          child: NovaAvatarDecoration(
            imageUrl: imageUrl,
            name: name,
            size: size,
            decorationId: item.id,
            animated: false,
            preview: true,
            onProfile: true,
            thumbnail: size * MediaQuery.devicePixelRatioOf(context) <= 144,
          ),
        );
      },
    );
  }
}

class NameplatePreview extends StatefulWidget {
  const NameplatePreview({
    super.key,
    required this.profile,
    required this.avatarId,
    required this.plateId,
    required this.placement,
    required this.onPlacement,
    required this.animate,
    required this.replay,
    required this.dark,
  });

  final UserProfile profile;
  final String avatarId, plateId;
  final MemberPlacement placement;
  final ValueChanged<MemberPlacement> onPlacement;
  final bool animate, dark;
  final int replay;

  @override
  State<NameplatePreview> createState() => _NameplatePreviewState();
}

class _NameplatePreviewState extends State<NameplatePreview> {
  final _social = SocialService.instance;
  MemberPlacement get _placement => widget.placement;
  Stream<List<ClanMember>>? _roster;
  final _stamp = DateTime.now();
  String? _clan;

  Stream<List<ClanMember>> _ranking(String clanId) {
    if (_clan != clanId || _roster == null) {
      _clan = clanId;
      _roster = ClanService.instance.watchMembers(clanId);
    }
    return _roster!;
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final chat = _placement == MemberPlacement.groupChat ||
        _placement == MemberPlacement.clanChat;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: AppSpacing.xs,
          children: [
            for (final placement in MemberPlacement.values)
              FluentChip(
                label: switch (placement) {
                  MemberPlacement.groupChat => loc.previewGroupChat,
                  MemberPlacement.clanChat => loc.previewClanChat,
                  MemberPlacement.groupMembers => loc.previewGroupMembers,
                  MemberPlacement.clanMembers => loc.previewClanMembers,
                  MemberPlacement.leaderboard => loc.rankingTitle,
                },
                selected: _placement == placement,
                onTap: () {
                  if (placement == _placement) return;
                  _roster = null;
                  widget.onPlacement(placement);
                },
              ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        AppSurface(
          child: NChatAppearanceScope(
            previewDark: widget.dark,
            child: ValueListenableBuilder<UserProfile>(
              valueListenable: _social.profileNotifier,
              builder: (context, _, _) {
                final document = _social.accountDocument;
                Widget member([int? rank, int? contribution]) => MemberIdentity.preview(
                  uid: _social.uid,
                  profile: widget.profile,
                  document: document,
                  avatarId: widget.avatarId,
                  nameplateId: widget.plateId,
                  animate: widget.animate,
                  playId: (widget.plateId, _placement, widget.replay),
                  placement: _placement,
                  rank: rank,
                  contribution: contribution,
                );
                if (!chat) {
                  final clan = UserRead.str(document, 'clanId');
                  final owner = _social.memberUid;
                  final ranked = _placement == MemberPlacement.leaderboard;
                  if (!ranked) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        member(),
                        const Divider(height: 1),
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.md,
                            vertical: AppSpacing.sm,
                          ),
                          child: Row(
                            children: [
                              FluentAvatar(
                                name: loc.naPreviewName,
                                avatar: '',
                                size: AppSpacing.buttonHeight,
                                draftPhoto: true,
                              ),
                              const SizedBox(width: AppSpacing.md),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(loc.naPreviewName, style: context.appColors.typography.bodyStrong),
                                    Text(loc.msgOnline, style: context.appColors.typography.bodySub),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  }
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
                    child: clan.isEmpty || owner == null
                        ? member()
                        : StreamBuilder<List<ClanMember>>(
                            key: ValueKey((owner, clan)),
                            stream: _ranking(clan),
                            builder: (context, snapshot) {
                              final roster = snapshot.data;
                              final index = roster?.indexWhere((row) => row.uid == owner) ?? -1;
                              if (index >= 0) return member(index + 1, roster![index].xp);
                              return Column(
                                children: [
                                  member(),
                                  if (snapshot.connectionState == ConnectionState.waiting)
                                    const AppLoading(size: AppIconSize.sm)
                                  else if (snapshot.hasError) ...[
                                    Text(loc.novaRankLoadFailed, style: context.appColors.typography.bodySub),
                                    AppButton.text(
                                      label: loc.retry,
                                      onPressed: () => setState(() => _roster = null),
                                    ),
                                  ] else
                                    Text(loc.novaRankMissing, style: context.appColors.typography.bodySub),
                                ],
                              );
                            },
                          ),
                  );
                }
                final look = NChatLook.of(context);
                final clock = DateFormat.Hm(loc.localeName);
                Widget bubble(bool mine, String text, DateTime time) {
                  final colors = look.bubble(mine);
                  return MessageBubbleSurface(
                    mine: mine,
                    joinedAbove: false,
                    showTail: true,
                    selected: false,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.md,
                      vertical: AppSpacing.sm,
                    ),
                    child: Wrap(
                      spacing: AppSpacing.sm,
                      crossAxisAlignment: WrapCrossAlignment.end,
                      children: [
                        Text(text, style: look.colors.typography.body.copyWith(color: colors.text)),
                        Text(clock.format(time), style: look.colors.typography.caption.copyWith(color: colors.timestamp)),
                      ],
                    ),
                  );
                }
                return NChatBackdrop(
                  child: Padding(
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        member(),
                        Padding(
                          padding: EdgeInsetsDirectional.only(
                            start: look.avatarSize + AppSpacing.md,
                            top: AppSpacing.xs,
                          ),
                          child: bubble(false, loc.naPreviewIn, _stamp.subtract(const Duration(minutes: 1))),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: bubble(true, loc.naPreviewOut, _stamp),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
