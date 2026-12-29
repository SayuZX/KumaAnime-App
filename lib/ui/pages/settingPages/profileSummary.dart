import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart' show NovaNameplate;
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';

class ProfileSummary extends StatefulWidget {
  const ProfileSummary({
    super.key,
    required this.profile,
    required this.userId,
    required this.name,
    required this.detail,
    required this.avatar,
    this.draftPhoto = false,
    this.action,
  });

  final UserProfile profile;
  final String? userId;
  final bool draftPhoto;
  final String name;
  final String detail;
  final String avatar;
  final Widget? action;

  @override
  State<ProfileSummary> createState() => _ProfileSummaryState();
}

class _ProfileSummaryState extends State<ProfileSummary> {
  String? _banner;
  ImageProvider? _image;

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final profile = widget.profile;
    final social = SocialService.instance;
    if (!widget.draftPhoto &&
        widget.userId != null &&
        widget.userId == social.uid) {
      return AppSurface(
        border: false,
        radius: AppRadius.md,
        child: NChatProfileHeader(
          uid: widget.userId!,
          document: social.accountDocument,
          profile: profile,
          fallbackName: widget.name,
          actions: Row(
            children: [
              Expanded(
                child: Text(widget.detail, style: palette.typography.bodySub),
              ),
              ?widget.action,
            ],
          ),
        ),
      );
    }
    if (_banner != profile.banner) {
      _banner = profile.banner;
      _image = fluentImageProvider(_banner);
    }
    final image = _image;
    final detail = widget.draftPhoto ? profile.visibleStatus : widget.detail;
    final showBanner =
        image != null ||
        profile.themeId != 1 ||
        profile.accentColor != null ||
        (profile.effect.isNotEmpty && profile.effect != 'none');
    return AppSurface(
      border: false,
      radius: AppRadius.md,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showBanner)
            Container(
              width: double.infinity,
              height: 96,
              color: profileTint(context, profile),
              child: image == null
                  ? null
                  : Image(
                      image: ResizeImage.resizeIfNeeded(
                        (720 * MediaQuery.devicePixelRatioOf(context))
                            .ceil()
                            .clamp(1, 2048),
                        null,
                        image,
                      ),
                      fit: BoxFit.cover,
                      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                    ),
            ),
          Padding(
            padding: AppSpacing.cardInsets,
            child: Row(
              children: [
                FluentAvatar(
                  userId: widget.userId,
                  onProfile: true,
                  draftPhoto: widget.draftPhoto,
                  avatar: widget.avatar,
                  name: widget.name,
                  size: 44,
                  ring:
                      profile.usernameEffect.colorValue ??
                      profileThemeColor(context, profile.themeId),
                  decorationId: profile.avatarDecorationId,
                  frameId: profile.avatarFrameId,
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      NovaNameplate(
                        uid: widget.userId,
                        inChat: false,
                        child: SizedBox(
                          width: double.infinity,
                          child: ProfileDisplayName(
                            profile: profile,
                            name: widget.name,
                          ),
                        ),
                      ),
                      if (!widget.draftPhoto &&
                          profile.visibleStatus.isNotEmpty)
                        Text(
                          profile.visibleStatus,
                          style: palette.typography.body,
                        ),
                      if (detail.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.xs),
                        Text(detail, style: palette.typography.bodySub),
                      ],
                      ProfileSocialLinks(
                        profile: profile,
                        preview: widget.draftPhoto,
                      ),
                    ],
                  ),
                ),
                if (widget.action != null) ...[
                  const SizedBox(width: AppSpacing.sm),
                  widget.action!,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
