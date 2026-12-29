import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userIdentity.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';

import 'decoration_flags.dart';

class NChatProfileHeader extends StatefulWidget {
  const NChatProfileHeader({
    super.key,
    required this.uid,
    required this.document,
    this.profile,
    this.actions,
    this.heroTag,
    this.selection,
    this.onPhoto,
    this.onBanner,
    this.fallbackName,
  });

  final String uid;
  final Map<String, dynamic> document;
  final UserProfile? profile;
  final Widget? actions;
  final Object? heroTag;
  final String Function(DecorationSlot)? selection;
  final VoidCallback? onPhoto, onBanner;
  final String? fallbackName;

  @override
  State<NChatProfileHeader> createState() => _NChatProfileHeaderState();
}

class _NChatProfileHeaderState extends State<NChatProfileHeader> {
  String? _banner;
  ImageProvider? _image;
  int _replay = 0;
  final _avatarTag = Object(), _coverTag = Object();

  void _expand(ImageProvider image, Object tag, String title) {
    final reduced = AppAnimations.disabled(context);
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) {
          final full = Image(
            image: ResizeImage.resizeIfNeeded(2048, null, image),
            fit: BoxFit.contain,
            semanticLabel: title,
            errorBuilder: (_, _, _) => const AppIcon(AppIcons.imageNotFound01),
          );
          return Scaffold(
            appBar: FluentAppBar(title: title),
            body: SafeArea(
              child: InteractiveViewer(
                maxScale: 5,
                child: Center(
                  child: reduced ? full : Hero(tag: tag, child: full),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: ProfileDecorationFlags.effects,
    builder: (context, _) => _buildHeader(context),
  );

  Widget _buildHeader(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final doc = widget.document;
    final profile = widget.profile ?? UserProfile.fromMap(doc);
    final preview = widget.selection != null;
    final name = preview && profile.displayName.isEmpty
        ? loc.epPreview
        : profile.resolvedName.isNotEmpty
        ? profile.resolvedName
        : widget.fallbackName ?? widget.uid;
    final palette = context.appColors;
    final theme = profileThemeColor(context, profile.themeId);
    final tint = profileTint(context, profile);
    final settings = profile.profileEffect;
    final prefs = DecorationController.instance.preferences;
    final flags = NChatSettings.instance;
    final motion =
        !AppAnimations.disabled(context) &&
        !settings.reducedMotion &&
        !prefs.reduceMotion &&
        !prefs.batterySaver &&
        !flags.flag('dataSaver');
    final effects =
        !flags.flag('disableDecorations') &&
        !flags.flag('disableProfileEffects');
    final decoration =
        widget.selection?.call(DecorationSlot.avatar) ??
        profile.avatarDecorationId;
    final plate = widget.selection?.call(DecorationSlot.nameplate);
    final effect = widget.selection?.call(DecorationSlot.effect);
    final ring = profile.usernameEffect.colorValue ?? theme;
    final online = doc.isNotEmpty && nchatOnline(doc);
    final hero = widget.heroTag ?? _avatarTag;
    final avatar = preview && decoration != 'none'
        ? NovaAvatarDecoration(
            name: name,
            preview: true,
            animated: motion,
            onProfile: true,
            size: 88,
            imageUrl: profile.avatar,
            ring: ring,
            decorationId: decoration,
          )
        : FluentAvatar(
            userId: preview || doc.isEmpty ? null : widget.uid,
            name: name,
            avatar: profile.avatar,
            size: 88,
            onProfile: true,
            draftPhoto: preview || doc.isEmpty,
            ring: ring,
            frameId: profile.frame,
            online: online,
            decorationId: decoration,
          );
    if (_banner != profile.banner) {
      _banner = profile.banner;
      _image = fluentImageProvider(_banner);
    }
    final image = _image;
    final cover = AspectRatio(
      aspectRatio: 3,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: [
              Color.alphaBlend(theme.withValues(alpha: .45), tint),
              tint,
            ],
          ),
        ),
        child: image == null
            ? null
            : Image(
                image: ResizeImage.resizeIfNeeded(
                  (MediaQuery.devicePixelRatioOf(context) * 640).ceil().clamp(
                    1,
                    1536,
                  ),
                  null,
                  image,
                ),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Center(child: AppIcon(AppIcons.imageNotFound01)),
              ),
      ),
    );
    final roles = [
      ...UserRead.strList(doc, const ['roles']),
      profile.role,
      profile.badge,
    ];
    final presence = doc.isEmpty
        ? ''
        : switch (online
              ? UserRead.nested(doc, 'nchatPrefs')['presence']
              : null) {
            'away' => loc.nchatAccountStatusAway,
            'busy' => loc.nchatAccountStatusBusy,
            _ => presenceLine(loc, doc),
          };
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ProfileDisplayName(profile: profile, name: name, maxLines: 3),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: NChatIdentityBadges(
                verified: UserIdentity.isVerified(doc),
                role: roles.where(NChatRoleBadge.hasBadge).firstOrNull ?? '',
                subscriberRole: nchatSubscriberRoleFrom(doc),
                subscriberBadgeIds: nchatSubscriberBadgeIdsFrom(doc),
                level: UserRead.integer(doc, 'level'),
                clanTag: UserRead.str(doc, 'clanId').isEmpty
                    ? ''
                    : UserRead.str(doc, 'clanTag'),
                size: AppIconSize.sm,
              ),
            ),
            if (profile.serverTag.isNotEmpty)
              FluentPill(label: profile.serverTag),
          ],
        ),
        Wrap(
          spacing: AppSpacing.sm,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (profile.username.isNotEmpty)
              Text('@${profile.username}', style: palette.typography.bodySub),
            if (profile.legacyUsername && profile.username.isNotEmpty)
              FluentPill(label: loc.epLegacyUsername),
            if (profile.pronouns.isNotEmpty)
              Text(profile.pronouns, style: palette.typography.caption),
            if (presence.isNotEmpty)
              Text(presence, style: palette.typography.caption),
          ],
        ),
      ],
    );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 48),
              child: Semantics(
                label: preview ? loc.epChangeBanner : loc.ncProfile,
                button: image != null || preview,
                child: GestureDetector(
                  onTap:
                      widget.onBanner ??
                      (image == null
                          ? null
                          : () => _expand(image, _coverTag, loc.ncProfile)),
                  child: RepaintBoundary(
                    child: !motion || image == null
                        ? cover
                        : Hero(tag: _coverTag, child: cover),
                  ),
                ),
              ),
            ),
            if (preview)
              PositionedDirectional(
                end: AppSpacing.sm,
                top: AppSpacing.sm,
                child: Material(
                  color: AppTokens.scrim,
                  shape: const CircleBorder(),
                  child: AppIconButton(
                    icon: AppIcons.image01,
                    color: AppTokens.overlayIcon,
                    tooltip: loc.epChangeBanner,
                    onPressed: widget.onBanner,
                  ),
                ),
              ),
            PositionedDirectional(
              start: AppSpacing.md,
              bottom: 0,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Semantics(
                    label: loc.epAvatar,
                    button: true,
                    child: GestureDetector(
                      onTap:
                          widget.onPhoto ??
                          () {
                            final image = fluentImageProvider(profile.avatar);
                            if (image != null)
                              _expand(image, hero, name);
                            else
                              showDialog<void>(
                                context: context,
                                builder: (context) => Dialog(
                                  child: Padding(
                                    padding: AppSpacing.cardInsetsRoomy,
                                    child: FluentAvatar(
                                      name: name,
                                      avatar: profile.avatar,
                                      userId: doc.isEmpty ? null : widget.uid,
                                      draftPhoto: true,
                                      size: 160,
                                      onProfile: true,
                                    ),
                                  ),
                                ),
                              );
                          },
                      child: !motion ? avatar : Hero(tag: hero, child: avatar),
                    ),
                  ),
                  if (preview)
                    AppIconButton(
                      filled: true,
                      icon: AppIcons.camera01,
                      tooltip: loc.epUploadAvatar,
                      onPressed: widget.onPhoto,
                    ),
                ],
              ),
            ),
            if (preview &&
                motion &&
                effects &&
                (effect != 'none' || plate != 'none'))
              PositionedDirectional(
                end: AppSpacing.sm,
                bottom: 0,
                child: AppIconButton(
                  icon: AppIcons.refresh,
                  tooltip: loc.epReplayPreview,
                  onPressed: () => setState(() => _replay++),
                ),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (preview)
                NovaNameplate.preview(
                  previewId: plate,
                  playId: (plate, _replay),
                  animate: motion,
                  child: identity,
                )
              else if (doc.isEmpty)
                identity
              else
                NovaNameplate(
                  uid: widget.uid,
                  inChat: false,
                  animate: motion,
                  child: identity,
                ),
              if (profile.visibleStatus.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: AppSurface(
                      color: tint,
                      border: false,
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.md,
                        vertical: AppSpacing.sm,
                      ),
                      child: Text(
                        profile.visibleStatus,
                        style: palette.typography.bodyStrong,
                      ),
                    ),
                  ),
                ),
              if (preview) ...[
                if (profile.bio.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: AppSpacing.sm),
                    child: Text(profile.bio),
                  ),
                ProfileSocialLinks(profile: profile, preview: true),
              ],
              if (widget.actions case final actions?)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: actions,
                ),
            ],
          ),
        ),
      ],
    );
    if (!preview) return body;
    return NovaProfileEffectOverlay(
      effectId: effects ? effect : null,
      playId: (effect, _replay, settings),
      duration: motion ? Duration(seconds: settings.seconds) : Duration.zero,
      intensity: settings.intensity,
      interactive: motion && settings.parallax,
      keepFrame: settings.keepFrame,
      child: body,
    );
  }
}
