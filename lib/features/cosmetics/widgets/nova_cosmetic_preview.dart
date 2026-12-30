import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/profile/profile.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';
import 'package:material_ui/material_ui.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import '../animation/cosmetic_art.dart';
import '../controllers/decoration_controller.dart';
import 'nova_avatar_decoration.dart';
import 'nova_nameplate.dart';
import 'nova_profile_effect_overlay.dart';

class NovaCosmeticPreview extends StatelessWidget {
  const NovaCosmeticPreview({
    super.key,
    required this.item,
    required this.imageUrl,
    required this.name,
    this.live = false,
    this.animated = true,
    this.replay = 0,
  });

  final DecorationProduct item;
  final String imageUrl, name;
  final bool live, animated;
  final int replay;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final controller = DecorationController.instance;
    final prefs = controller.preferences;
    final profile = SocialService.instance.profile;
    final settings = profile.profileEffect;
    final motion =
        live &&
        animated &&
        !AppAnimations.disabled(context) &&
        !prefs.reduceMotion &&
        !prefs.batterySaver &&
        !settings.reducedMotion;
    final remote = item.remote;
    final previewName = name.trim().isEmpty ? profile.resolvedName : name;
    if (!live && remote != null && item.slot != DecorationSlot.avatar) {
      return CosmeticArt(item: remote, thumbnail: true);
    }
    final avatarId = item.slot == DecorationSlot.avatar
        ? item.id
        : controller.selectedId;
    Widget avatar(double size) => NovaAvatarDecoration(
      key: ValueKey((avatarId, replay)),
      imageUrl: imageUrl,
      name: previewName,
      size: size,
      decorationId: avatarId,
      animated: motion && item.slot == DecorationSlot.avatar,
      preview: true,
      onProfile: true,
      thumbnail: !live && size * MediaQuery.devicePixelRatioOf(context) <= 144,
    );
    if (!live && item.slot == DecorationSlot.avatar) {
      return LayoutBuilder(
        builder: (_, bounds) =>
            Center(child: avatar(bounds.biggest.shortestSide * .86)),
      );
    }
    final effectId = item.slot == DecorationSlot.effect
        ? item.id
        : controller.selectedEffectId;
    final plateId = controller.selectedNameplateId;
    final banner = live ? fluentImageProvider(profile.banner) : null;
    final detail = profile.visibleStatus.isNotEmpty
        ? profile.visibleStatus
        : (profile.username.isEmpty ? '' : '@${profile.username}');
    final playId = (item.id, replay);
    final profilePreview = live && item.slot == DecorationSlot.effect;
    final preview = NovaProfileEffectOverlay(
      effectId: effectId,
      playId: playId,
      keepFrame: !live || settings.keepFrame,
      interactive: motion && settings.parallax,
      intensity: live ? settings.intensity : 1,
      duration: motion && item.slot == DecorationSlot.effect
          ? Duration(seconds: settings.seconds)
          : Duration.zero,
      child: LayoutBuilder(
        builder: (context, bounds) {
          final size = bounds.biggest.shortestSide;
          return ColoredBox(
            color: colors.layerAlt,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: profilePreview ? 130 : bounds.maxHeight * .42,
                  child: live
                      ? NovaBannerArt(
                          image: banner,
                          fallback: NovaBannerGenerator(
                            uid: SocialService.instance.uid ?? '',
                            profile: profile,
                            avatar: imageUrl,
                          ),
                        )
                      : Image.asset(
                          item.collection.artwork,
                          fit: BoxFit.cover,
                          excludeFromSemantics: true,
                        ),
                ),
                if (profilePreview) ...[
                  Positioned(left: 20, top: 82, child: avatar(88)),
                  Positioned(
                    left: 20,
                    right: 20,
                    top: 180,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NovaNameplate.preview(
                          previewId: plateId,
                          playId: playId,
                          animate: false,
                          child: Text(
                            previewName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.title,
                          ),
                        ),
                        if (detail.isNotEmpty)
                          Text(
                            detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: colors.typography.bodySub,
                          ),
                      ],
                    ),
                  ),
                ] else if (!live) ...[
                  avatar(size * .54),
                  Positioned(
                    left: 12,
                    right: 12,
                    bottom: 8,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        previewName,
                        maxLines: 1,
                        style: colors.typography.bodyStrong,
                      ),
                    ),
                  ),
                ] else
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: NovaNameplate.preview(
                      previewId: plateId,
                      playId: playId,
                      animate: false,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Row(
                          children: [
                            avatar((size * .41).clamp(46.0, 96.0)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    previewName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: colors.typography.title.copyWith(
                                      shadows: [
                                        Shadow(
                                          color: colors.background,
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (detail.isNotEmpty)
                                    Text(
                                      detail,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: colors.typography.bodySub,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
    if (!profilePreview) return preview;
    return FittedBox(
      fit: BoxFit.contain,
      child: SizedBox(width: 360, height: 704, child: preview),
    );
  }
}

class NameplatePreview extends StatelessWidget {
  const NameplatePreview({
    super.key,
    required this.plateId,
    required this.name,
    required this.imageUrl,
    required this.animate,
    required this.replay,
  });

  final String plateId, name, imageUrl;
  final bool animate;
  final int replay;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final id = Localizations.localeOf(context).languageCode == 'id';
    final profile = SocialService.instance.profile;
    final display = name.trim().isEmpty ? profile.resolvedName : name;
    final handle = profile.username.isEmpty ? '' : '@${profile.username}';
    final avatarId = DecorationController.instance.selectedId;
    Widget identity(
      String subtitle, {
      bool mini = false,
      bool conversation = false,
    }) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: colors.layer,
          borderRadius: BorderRadius.circular(AppRadius.md),
        ),
        child: NovaNameplate.preview(
          previewId: plateId,
          animate: mini && animate,
          playId: (plateId, replay),
          child: Padding(
            padding: EdgeInsets.all(mini ? 16 : 12),
            child: Row(
              children: [
                NovaAvatarDecoration(
                  imageUrl: imageUrl,
                  name: display,
                  size: mini ? 64 : 44,
                  decorationId: avatarId,
                  preview: true,
                  animated: false,
                  thumbnail: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (mini)
                        ProfileDisplayName(profile: profile, name: display)
                      else
                        Text(
                          display,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.bodyStrong,
                        ),
                      if (subtitle.isNotEmpty)
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.bodySub,
                        ),
                      if (mini && profile.visibleStatus.isNotEmpty)
                        Text(
                          profile.visibleStatus,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.caption,
                        ),
                    ],
                  ),
                ),
                if (!mini)
                  AppIcon(
                    conversation ? AppIcons.message01 : AppIcons.userGroup,
                    size: 18,
                    color: colors.textSub,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(id ? 'Percakapan' : 'Conversations'),
        identity(
          profile.visibleStatus.isEmpty ? handle : profile.visibleStatus,
          conversation: true,
        ),
        FluentOverline(id ? 'Daftar teman' : 'Friends'),
        identity(handle),
        FluentOverline(id ? 'Profil chat' : 'Chat profile'),
        identity(handle, mini: true),
      ],
    );
  }
}
