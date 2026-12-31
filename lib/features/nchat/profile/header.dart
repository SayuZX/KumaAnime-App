import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/core/social/userIdentity.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/cosmetics.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/profile/nova_banner_generator.dart';
import 'package:kumaanime/features/profile_customization/models/preview_motion.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/nchatBadge.dart';
import 'package:kumaanime/ui/models/widgets/profile/profileAppearance.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';

import 'decoration_flags.dart';
import 'immersive.dart';
import 'overview.dart' show ProfileBio;

export 'immersive.dart';

class NChatProfileHeader extends StatefulWidget {
  const NChatProfileHeader({
    super.key,
    required this.uid,
    required this.document,
    this.profile,
    this.actions,
    this.heroTag,
    this.selection,
    this.previewPlayId,
    this.onReplay,
    this.onPhoto,
    this.onBanner,
    this.fallbackName,
    this.focalPoint = Alignment.center,
  });

  final String uid;
  final Map<String, dynamic> document;
  final UserProfile? profile;
  final Widget? actions;
  final Object? heroTag;
  final String Function(DecorationSlot)? selection;
  final Object? previewPlayId;
  final VoidCallback? onPhoto, onBanner, onReplay;
  final String? fallbackName;
  final Alignment focalPoint;

  @override
  State<NChatProfileHeader> createState() => _NChatProfileHeaderState();
}

class _NChatProfileHeaderState extends State<NChatProfileHeader> {
  String? _banner;
  ImageProvider? _image;
  bool _entranceEnded = false;
  Timer? _presenceExpiry;
  DateTime? _onlineUntil;

  @override
  void didUpdateWidget(NChatProfileHeader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) _entranceEnded = false;
  }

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
    ProfileDecorationFlags.avatar,
    DecorationController.instance.settings,
  ]);

  void _expand(ImageProvider image, Object tag, String title) {
    final reduced = NovaProfileMetrics.reduced(context);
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
    final diameter = NovaProfileMetrics.diameter(width);
    final loc = AppLocalizations.of(context);
    final doc = widget.document;
    final profile = widget.profile ?? UserProfile.fromMap(doc);
    final preview = widget.selection != null;
    final editing = widget.onPhoto != null || widget.onBanner != null;
    final name = editing && profile.displayName.isEmpty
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
        !NovaProfileMetrics.reduced(context) &&
        !settings.reducedMotion &&
        !prefs.reduceMotion &&
        !prefs.batterySaver &&
        !flags.flag('dataSaver');
    final active = NChatPerformance.active(context);
    if (!preview && (!motion || !active)) {
      _entranceEnded = true;
    }
    final animate = motion && (preview || !_entranceEnded);
    final decoration =
        widget.selection?.call(DecorationSlot.avatar) ??
        profile.avatarDecorationId;
    final plate = widget.selection?.call(DecorationSlot.nameplate);
    final until = nchatOnlineUntil(doc);
    final online = until?.isAfter(DateTime.now()) == true;
    _schedulePresence(online && active ? until : null);
    final hero = widget.heroTag ?? _avatarTag;
    final avatar = FluentAvatar(
      key: preview ? ValueKey(widget.previewPlayId) : null,
      userId: preview || doc.isEmpty ? null : widget.uid,
      name: name,
      avatar: profile.avatar,
      size: diameter,
      onProfile: true,
      draftPhoto: preview || doc.isEmpty,
      frameId: profile.frame,
      online: online,
      decorationId: decoration,
      previewDecorationId: preview ? decoration : null,
    );
    if (_banner != profile.banner) {
      _banner = profile.banner;
      _image = fluentImageProvider(_banner);
    }
    final image = _image;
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
        !editing &&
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
          child: NovaIdentityName(
            uid: widget.uid,
            verified: verified,
            size: 22,
            reveal: animate && !preview,
            child: ProfileDisplayName(
              profile: profile,
              name: name,
              prominent: true,
              maxLines: 6,
            ),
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
    return NovaProfileHeader(
      banner: NovaProfileBanner(
        image: image,
        fallback: NovaBannerGenerator(uid: widget.uid, profile: profile),
        label: widget.onBanner != null ? loc.epChangeBanner : loc.nsBannerPrivacy,
        focalPoint: widget.focalPoint,
        accent: theme,
        tint: tint,
        heroTag: _coverTag,
        motion: motion,
        onTap:
            widget.onBanner ??
            (image == null
                ? null
                : () => _expand(image, _coverTag, loc.clanBanner)),
      ),
      coverAction: widget.onBanner != null
          ? NovaProfileAction(
              child: AppIconButton(
                icon: AppIcons.image01,
                tooltip: loc.epChangeBanner,
                onPressed: widget.onBanner,
              ),
            )
          : null,
      avatar: NovaProfileAvatar(
        label: loc.epAvatar,
        motion: motion,
        onTap:
            widget.onPhoto ??
            () {
              final image = fluentImageProvider(profile.avatar);
              if (image != null) {
                _expand(image, hero, name);
              } else {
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
              }
            },
        child: TickerMode(
          enabled: animate,
          child: motion ? Hero(tag: hero, child: avatar) : avatar,
        ),
      ),
      trailing: editing
          ? Wrap(
              spacing: AppSpacing.sm,
              children: [
                AppIconButton(
                  filled: true,
                  icon: AppIcons.camera01,
                  tooltip: loc.epUploadAvatar,
                  onPressed: widget.onPhoto,
                ),
                if (widget.onReplay != null && preview &&
                    canReplayPreview(context, settings, widget.selection!))
                  AppIconButton(
                    icon: AppIcons.refresh,
                    tooltip: loc.epReplayPreview,
                    onPressed: widget.onReplay,
                  ),
              ],
            )
          : inlineStatus && statusText != null
          ? AppSurface(
              radius: AppRadius.md,
              border: false,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.sm,
              ),
              child: statusText,
            )
          : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (preview)
            NovaNameplate.preview(
              previewId: prefs.enabled ? plate : 'none',
              playId: (plate, widget.previewPlayId),
              animate: motion,
              loadingIndicator: const AppLoading(size: 18),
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
            if (profile.bio.isNotEmpty) ...[
              if (!editing)
                FluentOverline(
                  loc.msgProfileAbout,
                  padding: const EdgeInsets.only(top: AppSpacing.lg, bottom: AppSpacing.sm),
                )
              else
                const SizedBox(height: AppSpacing.sm),
              ProfileBio(text: profile.bio),
            ],
            ProfileSocialLinks(profile: profile, preview: true),
          ],
          if (widget.actions case final actions?)
            Padding(
              padding: const EdgeInsets.only(top: AppSpacing.md),
              child: actions,
            ),
        ],
      ),
    );
  }
}
