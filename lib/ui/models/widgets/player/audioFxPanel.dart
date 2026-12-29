import 'package:kumaanime/core/ui/ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/audio/fx/audioFxProfile.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/audio/equalizerEditor.dart';
import 'package:provider/provider.dart';

String audioFxProfileName(AppLocalizations loc, AudioFxProfile profile) {
  if (!profile.isBuiltIn) return profile.customName ?? profile.id;
  switch (profile.id) {
    case 'anime':
      return loc.audioFxProfileAnime;
    case 'movie':
      return loc.audioFxProfileMovie;
    case 'music':
      return loc.audioFxProfileMusic;
    case 'game':
      return loc.audioFxProfileGame;
    case 'voice':
      return loc.audioFxProfileVoice;
    default:
      return loc.audioFxProfileFlat;
  }
}

class AudioFxPanel extends StatelessWidget {
  final bool compact;
  const AudioFxPanel({super.key, this.compact = true});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final fx = context.watch<AudioFxService>();
    final settings = fx.current;
    if (!fx.effectsSupported) return Text(loc.audioFxStatusUnsupported);
    final active = settings.enabled && fx.supportsEffect('equalizer');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          decoration: BoxDecoration(
            color: palette.layer,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: palette.textSub.withValues(alpha: 0.08)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  loc.audioFxTitle,
                  style: TextStyle(
                    color: palette.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              Switch(
                value: settings.enabled,
                activeTrackColor: palette.accent,
                onChanged: (v) => fx.setEnabled(v),
              ),
            ],
          ),
        ),
        if (settings.enabled && !active)
          Text(fx.playerAttached
              ? loc.audioFxStatusUnsupported
              : loc.audioFxStatusWaitingPlayer),
        const SizedBox(height: 10),
        SizedBox(
          height: 36,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: fx.profiles.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final profile = fx.profiles[index];
              final selected = settings.profileId == profile.id;
              return GestureDetector(
                onTap: active ? () => fx.selectProfile(profile.id) : null,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: selected
                        ? palette.accent
                        : palette.layer,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(
                      color: selected
                          ? palette.accent
                          : palette.textSub.withValues(alpha: 0.15),
                    ),
                  ),
                  child: Text(
                    audioFxProfileName(loc, profile),
                    style: TextStyle(
                      color:
                          selected ? palette.onAccent : palette.text,
                      fontSize: 12.5,
                      fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        IgnorePointer(
            ignoring: !active, child: EqualizerEditor(compact: compact)),
        const SizedBox(height: 8),
        if (fx.supportsEffect('dialogue'))
          _fxSlider(
            context,
            label: loc.audioFxDialogue,
            value: settings.dialogueEnhance,
            enabled: active,
            onChanged: (v) => fx.setDialogue(v),
          ),
        if (fx.supportsEffect('virtualizer'))
          _fxSlider(
            context,
            label: loc.audioFxVirtualizer,
            value: settings.virtualizerStrength,
            enabled: active,
            onChanged: (v) => fx.setVirtualizer(v),
          ),
      ],
    );
  }

  Widget _fxSlider(
    BuildContext context, {
    required String label,
    required double value,
    required bool enabled,
    required ValueChanged<double> onChanged,
  }) {
    final palette = context.appColors;
    return Opacity(
      opacity: enabled ? 1.0 : 0.4,
      child: Row(
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: TextStyle(color: palette.text, fontSize: 12.5),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Slider(
              value: value,
              min: 0,
              max: 1,
              activeColor: palette.accent,
              inactiveColor: palette.textSub.withValues(alpha: 0.25),
              onChanged: enabled ? onChanged : null,
            ),
          ),
          SizedBox(
            width: 38,
            child: Text(
              '${(value * 100).round()}%',
              textAlign: TextAlign.end,
              style: TextStyle(
                color: palette.textSub,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
