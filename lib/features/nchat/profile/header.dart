import 'dart:async';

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
  bool _entranceEnded = false;
  Timer? _presenceExpiry;
  DateTime? _onlineUntil;

  @override
  void dispose() {
    _presenceExpiry?.cancel();
    super.dispose();
  }

  void _schedulePresence(DateTime? until) {
    if (_onlineUntil == until) return;
    _onlineUntil = until;
    _presenceExpiry?.cancel();
    final remaining = until?.difference(DateTime.now());
    if (remaining != null && remaining > Duration.zero) {
      _presenceExpiry = Timer(remaining, () => setState(() {}));
    }
  }

  final _avatarTag = Object(), _coverTag = Object();
  late final _preferences = Listenable.merge([
    ProfileDecorationFlags.effects,
    DecorationController.instance.settings,
  ]);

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
    listenable: _preferences,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) =>
          _buildHeader(context, constraints.maxWidth),
    ),
  );

  Widget _buildHeader(BuildContext context, double width) {
    final inset = AppSpacing.gutter(width);
    final diameter = (width * .245).clamp(76.0, 112.0);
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
    if (!preview && (!motion || !TickerMode.valuesOf(context).enabled)) {
      _entranceEnded = true;
    }
    final animate = motion && (preview || !_entranceEnded);
    final effects =
        !flags.flag('disableDecorations') &&
        !flags.flag('disableProfileEffects');
    final decoration =
        widget.selection?.call(DecorationSlot.avatar) ??
        profile.avatarDecorationId;
    final plate = widget.selection?.call(DecorationSlot.nameplate);
    final effect = widget.selection?.call(DecorationSlot.effect);
    final ring = profile.usernameEffect.colorValue ?? theme;
    final until = nchatOnlineUntil(doc);
    final online = until?.isAfter(DateTime.now()) == true;
    _schedulePresence(
      online && TickerMode.valuesOf(context).enabled ? until : null,
    );
    final hero = widget.heroTag ?? _avatarTag;
    final avatar = preview && decoration != 'none'
        ? NovaAvatarDecoration(
            name: name,
            preview: true,
            animated: motion,
            onProfile: true,
            size: diameter,
            imageUrl: profile.avatar,
            ring: ring,
            decorationId: decoration,
          )
        : FluentAvatar(
            userId: preview || doc.isEmpty ? null : widget.uid,
            name: name,
            avatar: profile.avatar,
            size: diameter,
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
                  (MediaQuery.devicePixelRatioOf(context) * width).ceil().clamp(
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
    final verified = UserIdentity.isVerified(doc);
    final clan = UserRead.str(doc, 'clanId').isEmpty
        ? ''
        : UserRead.str(doc, 'clanTag');
    final presence =
        doc.isEmpty || UserRead.nested(doc, 'nchatPrefs')['showOnline'] == false
        ? ''
        : switch (online
              ? UserRead.nested(doc, 'nchatPrefs')['presence']
              : null) {
            'away' => loc.nchatAccountStatusAway,
            'busy' => loc.nchatAccountStatusBusy,
            _ => presenceLine(loc, doc),
          };
    final status = profile.visibleStatus;
    final inlineStatus =
        !preview &&
        width >= 300 &&
        status.length <= 34 &&
        !status.contains('\n') &&
        MediaQuery.textScalerOf(context).scale(14) <= 20;
    final statusText = status.isEmpty
        ? null
        : Semantics(
            label: loc.msgProfileStatus,
            child: Text(status, style: palette.typography.body),
          );
    final identity = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: ProfileDisplayName(
                  profile: profile,
                  name: name,
                  prominent: true,
                  maxLines: 6,
                ),
              ),
              if (verified) ...[
                const SizedBox(width: AppSpacing.itemTight),
                NChatVerifiedBadge(
                  size: MediaQuery.textScalerOf(context)
                      .scale(AppIconSize.md)
                      .clamp(AppIconSize.md, 28),
                ),
              ],
            ],
          ),
        ),
        Wrap(
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (profile.username.isNotEmpty)
              Text('@${profile.username}', style: palette.typography.bodySub),
            if (profile.legacyUsername && profile.username.isNotEmpty)
              FluentPill(label: loc.epLegacyUsername),
            if (profile.pronouns.isNotEmpty)
              Text(profile.pronouns, style: palette.typography.caption),
            if (clan.isNotEmpty) NChatClanTag(tag: clan, size: 12),
            if (profile.serverTag.isNotEmpty && profile.serverTag != clan)
              FluentPill(label: profile.serverTag),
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
              padding: EdgeInsets.only(bottom: diameter * .52 + AppSpacing.xs),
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
            if (inlineStatus && statusText != null)
              Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  inset + diameter + AppSpacing.md,
                  width / 3 + AppSpacing.sm,
                  inset,
                  AppSpacing.xs,
                ),
                child: AppSurface(
                  radius: AppRadius.md,
                  border: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                    vertical: AppSpacing.sm,
                  ),
                  child: statusText,
                ),
              ),
            PositionedDirectional(
              start: inset - AppSpacing.xs,
              top: width / 3 - diameter * .48 - AppSpacing.xs,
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
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.background,
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(AppSpacing.xs),
                          child: TickerMode(
                            enabled: animate,
                            child: motion
                                ? Hero(tag: hero, child: avatar)
                                : avatar,
                          ),
                        ),
                      ),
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
          padding: EdgeInsets.fromLTRB(
            inset,
            AppSpacing.xs,
            inset,
            AppSpacing.sm,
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
                  animate: animate,
                  child: identity,
                ),
              if (statusText != null && !inlineStatus)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: statusText,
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
                  padding: const EdgeInsets.only(top: AppSpacing.md),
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
