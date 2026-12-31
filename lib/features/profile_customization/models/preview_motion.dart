import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';

/// Replay is an explicit preview action, but never overrides accessibility or
/// device limits. Nameplates in community rows use the viewer's own settings.
bool canReplayPreview(
  BuildContext context,
  ProfileEffectSettings settings,
  String Function(DecorationSlot) selection, {
  DecorationSlot? slot,
}) {
  final prefs = DecorationController.instance.preferences;
  final flags = NChatSettings.instance;
  if (!prefs.enabled ||
      prefs.reduceMotion ||
      prefs.batterySaver ||
      NovaProfileMetrics.reduced(context) ||
      flags.flag('dataSaver') ||
      flags.flag('disableAnimations') ||
      flags.number('motionPercent') <= 0 ||
      flags.flag('simplifiedChat') ||
      flags.flag('disableDecorations') ||
      (slot != DecorationSlot.nameplate && settings.reducedMotion)) {
    return false;
  }
  bool active(DecorationSlot target) =>
      (slot == null || slot == target) && selection(target) != 'none';
  if (slot == DecorationSlot.nameplate) return active(DecorationSlot.nameplate);
  if (!flags.flag('disableAvatarAnimation') && active(DecorationSlot.avatar)) {
    return true;
  }
  return !flags.flag('disableProfileEffects') &&
      settings.intensity > 0 &&
      active(DecorationSlot.effect);
}
