import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/nchat/performance/performance.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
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
      NovaProfileMetrics.reduced(context) ||
      flags.flag('disableDecorations') ||
      (slot != DecorationSlot.nameplate && settings.reducedMotion)) {
    return false;
  }
  if (slot == DecorationSlot.nameplate) {
    return (!inChat || flags.flag('showNameplatesInChat')) &&
        selection(DecorationSlot.nameplate) != 'none';
  }
  if (slot != DecorationSlot.effect && !flags.flag('disableAvatarAnimation')) {
    final avatar = selection(DecorationSlot.avatar);
    final high = NChatPerformance.effectsTier(context) == NChatTier.high;
    final chatAllowsMotion = !inChat || (prefs.showInChat && high);
    final wraithAllowed = avatar != 'wraith' || (!inChat && high);
    if (avatar != 'none' && chatAllowsMotion && wraithAllowed) return true;
  }
  return !inChat &&
      slot != DecorationSlot.avatar &&
      !flags.flag('disableProfileEffects') &&
      settings.intensity > 0 &&
      selection(DecorationSlot.effect) != 'none';
}
