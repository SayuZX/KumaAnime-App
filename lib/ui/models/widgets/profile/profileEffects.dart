import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';
import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userFields.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/nchat/profile/decoration_flags.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';

/// The public selection is server-issued. A profile document only controls how
/// it plays. Wait for both snapshots so a reduced-motion profile never flashes.
class ProfileEffectOverlay extends StatefulWidget {
  const ProfileEffectOverlay({
    super.key,
    required this.uid,
    required this.child,
    this.settings = const ProfileEffectSettings(),
    this.active = true,
  });

  ProfileEffectOverlay.peer({
    super.key,
    required this.uid,
    required this.child,
    required Map<String, dynamic>? document,
  }) : settings = document == null
           ? null
           : ProfileEffectSettings.fromMap(document[UserFields.profileEffect]),
       active = true;

  final String? uid;
  final Widget child;
  final ProfileEffectSettings? settings;
  final bool active;

  @override
  State<ProfileEffectOverlay> createState() => _ProfileEffectOverlayState();
}

class _ProfileEffectOverlayState extends State<ProfileEffectOverlay> {
  late final _selections = DecorationController.instance.selections;
  ValueListenable<String?>? _choice;

  @override
  void initState() {
    super.initState();
    ProfileDecorationFlags.effects.addListener(_changed);
    _bind();
  }

  void _bind() {
    final uid = widget.uid;
    if (uid != null && SocialService.validProfileUid(uid)) {
      _choice = _selections.retain(uid, slot: DecorationSlot.effect)
        ..addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  void _unbind(String? uid) {
    if (_choice == null) return;
    _choice!.removeListener(_changed);
    _selections.release(uid!);
    _choice = null;
  }

  @override
  void didUpdateWidget(ProfileEffectOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uid != widget.uid) {
      _unbind(oldWidget.uid);
      _bind();
    }
  }

  @override
  void dispose() {
    _unbind(widget.uid);
    ProfileDecorationFlags.effects.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final settings = widget.settings;
    final flags = NChatSettings.instance;
    return ValueListenableBuilder<DecorationPreferences>(
      valueListenable: DecorationController.instance.settings,
      child: widget.child,
      builder: (_, prefs, child) => NovaProfileEffectOverlay(
        effectId: settings == null ? null : _choice?.value,
        active:
            widget.active &&
            !flags.flag('disableProfileEffects') &&
            !flags.flag('disableDecorations'),
        playId: widget.uid,
        duration:
            settings == null ||
                settings.reducedMotion ||
                flags.flag('dataSaver') ||
                prefs.reduceMotion ||
                prefs.batterySaver
            ? Duration.zero
            : Duration(seconds: settings.seconds),
        intensity: prefs.enabled ? settings?.intensity ?? 0 : 0,
        interactive: settings?.parallax ?? false,
        keepFrame: settings?.keepFrame ?? false,
        child: child!,
      ),
    );
  }
}
