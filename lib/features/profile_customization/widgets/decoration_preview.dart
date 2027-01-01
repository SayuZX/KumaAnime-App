import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/features/nchat/profile/header.dart';
import 'package:kumaanime/features/nchat/profile/repository.dart'
    show ProfileRepository, ProfileSession;
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import '../models/preview_motion.dart';

/// Modal routes must stop displaying the private editor draft on sign-out.
MaterialPageRoute<T> customizationRoute<T>(Widget child) {
  final social = SocialService.instance;
  final member = social.memberUid;
  final uid = social.uid;
  final session = member == null ? null : ProfileRepository(member);
  return MaterialPageRoute<T>(
    builder: (context) => session != null
        ? ProfileSession(repo: session, child: child)
        : ValueListenableBuilder(
            valueListenable: social.profileNotifier,
            child: child,
            builder: (context, _, body) => uid == social.uid
                ? body!
                : Scaffold(
                    appBar: FluentAppBar(
                      title: AppLocalizations.of(context).ahSignInAgain,
                    ),
                  ),
          ),
  );
}

/// A standalone preview reserves the entire source canvas. Long bios can
/// extend below it without rescaling the artwork or the avatar.
class DraftEffectViewport extends StatelessWidget {
  const DraftEffectViewport({
    super.key,
    required this.effectId,
    required this.settings,
    required this.replay,
    required this.child,
    this.complete = false,
  });

  final bool complete;
  final String effectId;
  final ProfileEffectSettings settings;
  final int replay;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: DecorationController.instance.settings,
    child: child,
    builder: (context, prefs, child) {
      final reduced =
          settings.reducedMotion ||
          previewMotionDisabled(prefs) ||
          AppAnimations.disabled(context);
      return NovaProfileEffectOverlay(
        effectId: effectId,
        preview: true,
        playId: (effectId, replay),
        duration: reduced ? Duration.zero : Duration(seconds: settings.seconds),
        intensity: prefs.enabled ? settings.intensity : 0,
        interactive: settings.parallax && !reduced,
        loadingIndicator: const AppLoading(),
        child: !complete ? child! : LayoutBuilder(
          builder: (context, bounds) => ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: bounds.maxWidth.clamp(0.0, NovaProfileMetrics.contentWidth) /
                  NovaProfileMetrics.effectAspect,
            ),
            child: child,
          ),
        ),
      );
    },
  );
}

class DraftProfileHeader extends StatelessWidget {
  const DraftProfileHeader({
    super.key,
    required this.profile,
    required this.selection,
    required this.replay,
    this.avatarTag,
    this.onPhoto,
    this.onBanner,
    this.onReplay,
  });

  final UserProfile profile;
  final String Function(DecorationSlot) selection;
  final int replay;
  final Object? avatarTag;
  final VoidCallback? onPhoto, onBanner, onReplay;

  @override
  Widget build(BuildContext context) {
    final social = SocialService.instance;
    return ValueListenableBuilder<UserProfile>(
      valueListenable: social.profileNotifier,
      builder: (context, _, _) => NChatProfileHeader(
        uid: social.uid ?? '',
        document: social.accountDocument,
        profile: profile,
        heroTag: avatarTag,
        selection: selection,
        previewPlayId: replay,
        onReplay: onReplay,
        onPhoto: onPhoto,
        onBanner: onBanner,
      ),
    );
  }
}

/// Render at the actual chat, list and profile diameters rather than scaling
/// one captured image. A replay replaces the decoders, not the scroll view.
class DraftAvatarSizes extends StatelessWidget {
  const DraftAvatarSizes({
    super.key,
    required this.profile,
    required this.avatarId,
    required this.replay,
  });

  final UserProfile profile;
  final String avatarId;
  final int replay;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final large = NovaProfileMetrics.diameter(box.maxWidth)
            .clamp(0.0, box.maxWidth / 3);
        final style = context.appColors.typography.bodySub;
        Widget sample(String label, double diameter) => Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: AppSpacing.sm,
            children: [
              SizedBox(
                height: large,
                child: Center(
                  child: FluentAvatar(
                    avatar: profile.avatar,
                    name: profile.resolvedName,
                    frameId: profile.frame,
                    size: diameter.clamp(0.0, large),
                    draftPhoto: true,
                    onProfile: true,
                    previewDecorationId: avatarId,
                  ),
                ),
              ),
              Text(label, textAlign: TextAlign.center, style: style),
            ],
          ),
        );
        return Row(
          key: ValueKey(replay),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            sample(loc.sizeSmall, NChatTokens.avatarSize),
            sample(loc.sizeMedium, AppSpacing.touchTarget),
            sample(loc.sizeLarge, large),
          ],
        );
      },
    );
  }
}
