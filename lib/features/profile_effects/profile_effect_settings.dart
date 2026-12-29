import 'package:kumaanime/core/social/profile_effect.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/social/userProfile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/avatar_decoration/models/decoration_model.dart';
import 'package:kumaanime/features/cosmetics/controllers/decoration_controller.dart';
import 'package:kumaanime/features/cosmetics/providers/cosmetic_provider.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_profile_effect_overlay.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/settingPages/profileSummary.dart';
import 'package:material_ui/material_ui.dart';

class ProfileEffectSettingsTile extends StatelessWidget {
  const ProfileEffectSettingsTile({
    super.key,
    required this.profile,
    required this.name,
    required this.enabled,
    required this.onChanged,
    this.effectId,
  });

  final UserProfile profile;
  final TextEditingController name;
  final bool enabled;
  final String? effectId;
  final ValueChanged<ProfileEffectSettings> onChanged;

  Future<void> _open(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final id = effectId ?? DecorationController.instance.selectedEffectId;
    final result = await Navigator.of(context).push<ProfileEffectSettings>(
      MaterialPageRoute(
        builder: (_) => ProfileEffectPreview(
          profile: profile,
          name: name.text.trim(),
          effectId: id,
        ),
      ),
    );
    if (context.mounted && result != null) onChanged(result);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final settings = profile.profileEffect;
    return FluentNavTile(
      icon: AppIcons.layers01,
      title: loc.epEffectSettings,
      description: settings.reducedMotion
          ? loc.apReduceMotion
          : '${loc.epEffectSeconds(settings.seconds)} · ${(settings.intensity * 100).round()}%',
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
  });

  final UserProfile profile;
  final String name;
  final String effectId;

  @override
  State<ProfileEffectPreview> createState() => _ProfileEffectPreviewState();
}

class _ProfileEffectPreviewState extends State<ProfileEffectPreview> {
  late ProfileEffectSettings _settings = widget.profile.profileEffect;
  int _replay = 0;

  void _update(ProfileEffectSettings next) => setState(() => _settings = next);

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = _settings;
    final id = activeDecorationId(widget.effectId);
    final viewer = DecorationController.instance.preferences;
    final reduced =
        s.reducedMotion ||
        viewer.reduceMotion ||
        viewer.batterySaver ||
        AppAnimations.disabled(context);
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
      body: NovaProfileEffectOverlay(
        effectId: id,
        playId: _replay,
        duration: reduced ? Duration.zero : Duration(seconds: s.seconds),
        intensity: s.intensity,
        interactive: s.parallax,
        keepFrame: s.keepFrame,
        child: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.xl,
                  vertical: AppSpacing.xxl,
                ),
                children: [
                  CosmeticProvider(
                    id: id,
                    builder: (context, item) {
                      final title = item?.title;
                      return FluentOverline(
                        title == null ? loc.epPreview : '${loc.epPreview} · $title',
                      );
                    },
                  ),
                  ProfileSummary(
                    profile: widget.profile,
                    userId: SocialService.instance.uid,
                    draftPhoto: true,
                    name: widget.name.isEmpty
                        ? widget.profile.resolvedName
                        : widget.name,
                    avatar: widget.profile.avatar,
                    detail: widget.profile.customStatus,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  if (id != 'none')
                    AppButton.secondary(
                      icon: AppIcons.refresh,
                      label: loc.epReplayPreview,
                      expand: true,
                      onPressed: reduced || s.intensity == 0
                          ? null
                          : () => setState(() => _replay++),
                    ),
                  const SizedBox(height: AppSpacing.lg),
                  AppSurface(
                    padding: EdgeInsets.zero,
                    child: Column(
                      children: [
                        FluentSliderTile(
                          icon: AppIcons.clock01,
                          title: loc.imDuration,
                          valueLabel: loc.epEffectSeconds(s.seconds),
                          value: s.seconds.toDouble(),
                          min: 1,
                          max: ProfileEffectSettings.maxSeconds.toDouble(),
                          divisions: ProfileEffectSettings.maxSeconds - 1,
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
                              : (value) => _update(s.copyWith(parallax: value)),
                        ),
                        FluentSwitchTile(
                          title: loc.apReduceMotion,
                          value: s.reducedMotion,
                          onChanged: (value) =>
                              _update(s.copyWith(reducedMotion: value)),
                        ),
                        FluentSwitchTile(
                          title: loc.epKeepFrame,
                          value: s.keepFrame,
                          onChanged: (value) =>
                              _update(s.copyWith(keepFrame: value)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: AppSpacing.md),
                  Text(loc.epEffectHint, style: colors.typography.bodySub),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
