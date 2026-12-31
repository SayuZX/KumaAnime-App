import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/nchat/profile/immersive.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/features/profile_customization/models/customization_strings.dart';
import 'package:kumaanime/features/profile_customization/widgets/decoration_preview.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class ProfileEffectSettingsTile extends StatelessWidget {
  const ProfileEffectSettingsTile({
    super.key,
    required this.profile,
    required this.enabled,
    required this.onChanged,
    required this.selection,
  });

  final UserProfile profile;
  final bool enabled;
  final String Function(DecorationSlot) selection;
  final ValueChanged<ProfileEffectSettings> onChanged;

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final result = await Navigator.of(context).push<ProfileEffectSettings>(
      customizationRoute(
        ProfileEffectPreview(
          profile: profile,
          name: profile.resolvedName,
          effectId: selection(DecorationSlot.effect),
          selection: selection,
        ),
      ),
    );
    if (context.mounted && result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final settings = profile.profileEffect;
    final duration = settings.seconds == ProfileEffectSettings.maxSeconds
        ? loc.originalTiming : loc.epEffectSeconds(settings.seconds);
    return FluentNavTile(
      icon: AppIcons.layers01,
      title: loc.epEffectSettings,
      description: settings.reducedMotion
          ? loc.apReduceMotion
          : '$duration · ${(settings.intensity * 100).round()}%',
      onTap: enabled ? () => _open(context) : null,
    );
  }
}

/// Applies preferences to the edit draft only. Equipping an effect remains a
/// separate, server-authorized action in the decoration picker.
class ProfileEffectPreview extends StatefulWidget {
  const ProfileEffectPreview({
    super.key,
    required this.profile,
    required this.name,
    required this.effectId,
    this.selection,
  });

  final String Function(DecorationSlot)? selection;
  final UserProfile profile;
  final String name;
  final String effectId;

  @override
  State<ProfileEffectPreview> createState() => _ProfileEffectPreviewState();
}

class _ProfileEffectPreviewState extends State<ProfileEffectPreview> {
  late final _draft = widget.profile.copy()
    ..displayName = widget.name.isEmpty
        ? widget.profile.resolvedName
        : widget.name;
  final _scroll = ScrollController();
  int _replay = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _update(ProfileEffectSettings next) =>
      setState(() => _draft.profileEffect = next);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = _draft.profileEffect;
    final id = activeDecorationId(widget.effectId);
    final viewer = DecorationController.instance.preferences;
    final flags = NChatSettings.instance;
    final reduced =
        !viewer.enabled ||
        viewer.dataSaver ||
        flags.flag('dataSaver') ||
        flags.flag('disableAnimations') ||
        flags.number('motionPercent') <= 0 ||
        flags.flag('simplifiedChat') ||
        flags.flag('disableDecorations') ||
        flags.flag('disableProfileEffects') ||
        s.reducedMotion ||
        viewer.reduceMotion ||
        viewer.batterySaver ||
        NovaProfileMetrics.reduced(context);
    return Scaffold(
      backgroundColor: colors.background,
      appBar: FluentAppBar(
        title: loc.epEffectSettings,
        actions: [
          AppButton.subtle(
            label: loc.genresApply,
            onPressed: () => Navigator.of(context).pop(s),
          ),
        ],
      ),
      body: DraftEffectViewport(
        effectId: id,
        replay: _replay,
        settings: s,
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: SingleChildScrollView(
                controller: _scroll,
                padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DraftProfileHeader(
                      profile: _draft,
                      selection:
                          widget.selection ??
                          DecorationController.instance.selected,
                      replay: _replay,
                    ),
                    const SizedBox(height: AppSpacing.sm),
                    if (id != 'none')
                      AppButton.secondary(
                        icon: AppIcons.refresh,
                        label: loc.epReplayPreview,
                        expand: true,
                        onPressed: reduced || s.intensity == 0
                            ? null
                            : () {
                                _scroll.jumpTo(0);
                                setState(() => _replay++);
                              },
                      ),
                    const SizedBox(height: AppSpacing.lg),
                    AppSurface(
                      padding: EdgeInsets.zero,
                      child: Column(
                        children: [
                          FluentSliderTile(
                            icon: AppIcons.clock01,
                            title: loc.maxEffectDuration,
                            valueLabel: s.seconds == ProfileEffectSettings.maxSeconds
                                ? loc.originalTiming : loc.epEffectSeconds(s.seconds),
                            value: s.seconds.toDouble(),
                            min: ProfileEffectSettings.minSeconds.toDouble(),
                            max: ProfileEffectSettings.maxSeconds.toDouble(),
                            divisions:
                                ProfileEffectSettings.maxSeconds -
                                ProfileEffectSettings.minSeconds,
                            enabled: !reduced,
                            onChanged: (value) =>
                                _update(s.copyWith(seconds: value.round())),
                          ),
                          FluentSliderTile(
                            icon: AppIcons.sparkles,
                            title: loc.apAnimationIntensity,
                            valueLabel: '${(s.intensity * 100).round()}%',
                            value: s.intensity,
                            min: 0,
                            max: 1,
                            divisions: 20,
                            onChanged: (value) =>
                                _update(s.copyWith(intensity: value)),
                          ),
                          FluentSwitchTile(
                            title: loc.epParallax,
                            description: loc.epParallaxDetail,
                            value: s.parallax,
                            onChanged: reduced
                                ? null
                                : (value) =>
                                      _update(s.copyWith(parallax: value)),
                          ),
                          FluentSwitchTile(
                            title: loc.apReduceMotion,
                            value: s.reducedMotion,
                            onChanged: (value) =>
                                _update(s.copyWith(reducedMotion: value)),
                          ),
                          AppButton.text(
                            label: loc.ncResetDefault,
                            onPressed: () =>
                                _update(const ProfileEffectSettings()),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppSpacing.lg,
                      ),
                      child: Text(
                        loc.epEffectHint,
                        style: colors.typography.bodySub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
