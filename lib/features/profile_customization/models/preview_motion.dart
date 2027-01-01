import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/ui/animations/app_animations.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';

bool previewMotionDisabled(DecorationPreferences prefs) {
  final flags = NChatSettings.instance;
  return prefs.reduceMotion ||
      prefs.dataSaver ||
      prefs.batterySaver ||
      flags.flag('dataSaver') ||
      flags.flag('simplifiedChat') ||
      NChatTokens.reduceMotion;
}

bool profileMotionDisabled(BuildContext context, DecorationPreferences prefs) {
  final flags = NChatSettings.instance;
  return !prefs.enabled ||
      flags.flag('disableDecorations') ||
      flags.flag('disableProfileEffects') ||
      previewMotionDisabled(prefs) ||
      AppAnimations.disabled(context);
}

/// Replay is an explicit preview action, but never overrides accessibility or
/// device limits. Nameplates in community rows use the viewer's own settings.
bool canReplayPreview(
  BuildContext context,
  ProfileEffectSettings settings,
  String Function(DecorationSlot) selection, {
  DecorationSlot? slot,
  bool inChat = false,
}) {
  final prefs = DecorationController.instance.preferences;
  final flags = NChatSettings.instance;
  if (!prefs.enabled ||
      previewMotionDisabled(prefs) ||
      AppAnimations.disabled(context) ||
      flags.flag('disableDecorations') ||
      (slot != DecorationSlot.nameplate && settings.reducedMotion)) {
    return false;
  }
  final tier = NChatPerformance.effectsTier(context);
  if (slot == DecorationSlot.nameplate) {
    return tier != NChatTier.lite &&
        (!inChat || flags.flag('showNameplatesInChat')) &&
        selection(DecorationSlot.nameplate) != 'none';
  }
  if (tier != NChatTier.lite &&
      slot != DecorationSlot.effect &&
      !flags.flag('disableAvatarAnimation')) {
    final avatar = selection(DecorationSlot.avatar);
    final high = tier == NChatTier.high;
    final chatAllowsMotion = !inChat || (prefs.showInChat && high);
    final wraithAllowed = avatar != 'wraith' || (!inChat && high);
    if (activeDecorationId(avatar) != 'none' && chatAllowsMotion && wraithAllowed) return true;
  }
  if (inChat ||
      slot == DecorationSlot.avatar ||
      flags.flag('disableProfileEffects') ||
      settings.intensity <= 0) {
    return false;
  }
  // Lite plays selected original effects with a smaller decode budget, even
  // though header transitions and legacy WebP entrances are disabled.
  final effect = activeDecorationId(selection(DecorationSlot.effect));
  return effect.startsWith('effect_') &&
      (tier != NChatTier.lite || DecorationController.instance.cdn.catalog.value[effect]?.original == true);
}
