import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/features/audio/audio_text.dart';
import 'package:kumaanime/features/audio/spatial_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/player/audioFxPanel.dart'
    show audioFxProfileName;
import 'package:provider/provider.dart';

class AndroidFxColors {
  final Color fg;
  final Color fgSub;
  final Color layer;
  final Color stroke;

  const AndroidFxColors(
      {required this.fg,
      required this.fgSub,
      required this.layer,
      required this.stroke});

  factory AndroidFxColors.of(bool dark) {
    if (dark) {
      return AndroidFxColors(
        fg: Colors.white,
        fgSub: Colors.white.withValues(alpha: 0.65),
        layer: Colors.white.withValues(alpha: 0.08),
        stroke: Colors.white.withValues(alpha: 0.12),
      );
    }
    return AndroidFxColors(
      fg: AppTokens.text,
      fgSub: AppTokens.textSub,
      layer: AppTokens.layer,
      stroke: AppTokens.stroke,
    );
  }
}

class AndroidAudioFxPanel extends StatelessWidget {
  final bool compact;
  final bool dark;

  const AndroidAudioFxPanel(
      {super.key, this.compact = false, this.dark = false});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final fx = context.watch<AudioFxService>();
    final s = fx.current;
    final c = AndroidFxColors.of(dark);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            AppIcon(AppIcons.audioWave01,
                size: AppIconSize.md, color: palette.accent),
            const SizedBox(width: 10),
            Expanded(
                child: Text(loc.audioFxTitle,
                    style: palette.typography.subtitle.copyWith(color: c.fg))),
            Switch(
              value: s.enabled,
              activeThumbColor: palette.onAccent,
              activeTrackColor: palette.accent,
              onChanged: fx.effectsSupported ? fx.setEnabled : null,
            ),
          ],
        ),
        _engineStatus(loc, fx, c),
        SpatialAudioObserver(builder: (context, spatial) {
          final text = AudioText.of(context);
          return ListTile(
            contentPadding: EdgeInsets.zero,
            leading: AppIcon(AppIcons.headphones, color: palette.accent),
            title: Text(text.spatial, style: palette.typography.bodyStrong),
            subtitle: Text('${text.preset(spatial.preset)} · ${text.status(spatial.status)}'),
            onTap: () => openAudioPage(context, const SpatialAudioPage()),
          );
        }),
        const SizedBox(height: 12),
        AnimatedOpacity(
          duration: AppAnimations.fast,
          opacity: s.enabled && fx.supportsEffect('equalizer') ? 1 : 0.45,
          child: IgnorePointer(
            ignoring: !s.enabled || !fx.supportsEffect('equalizer'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 40,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: fx.profiles.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final p = fx.profiles[i];
                      return FluentChip(
                        label: audioFxProfileName(loc, p),
                        icon: p.isBuiltIn ? null : AppIcons.user,
                        selected: s.profileId == p.id,
                        onTap: () => fx.selectProfile(p.id),
                        onLongPress: p.isBuiltIn
                            ? null
                            : () async {
                                final ok = await AppDialog.confirm(
                                  context,
                                  title: loc.audioFxDeletePreset,
                                  body: audioFxProfileName(loc, p),
                                  confirmLabel: loc.audioFxDeletePreset,
                                  danger: true,
                                );
                                if (ok) fx.deleteProfile(p.id);
                              },
                      );
                    },
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                        child: Text(loc.audioFxBandCount,
                            style: palette.typography.bodyStrong
                                .copyWith(color: c.fg, fontSize: 14))),
                    ...FxBands.supportedCounts.map(
                      (n) => Padding(
                        padding: const EdgeInsets.only(left: 6),
                        child: FluentChip(
                            label: '$n',
                            selected: s.bandCount == n,
                            onTap: () => fx.setBandCount(n)),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                AndroidEqualizer(compact: compact, dark: dark),
                const SizedBox(height: 8),
                if (fx.supportsEffect('preamp'))
                  _slider(
                    c,
                    icon: AppIcons.volumeHigh,
                    title: loc.audioFxPreamp,
                    valueLabel:
                        '${s.preampDb >= 0 ? '+' : ''}${s.preampDb.toStringAsFixed(1)} dB',
                    value: s.preampDb,
                    min: -12,
                    max: 12,
                    onChanged: fx.setPreamp,
                  ),
                if (fx.supportsEffect('dialogue'))
                  _slider(
                    c,
                    icon: AppIcons.mic01,
                    title: loc.audioFxDialogue,
                    description: compact ? null : loc.audioFxDialogueDesc,
                    valueLabel: '${(s.dialogueEnhance * 100).round()}%',
                    value: s.dialogueEnhance,
                    min: 0,
                    max: 1,
                    onChanged: fx.setDialogue,
                  ),
                if (fx.supportsEffect('virtualizer'))
                  _slider(
                    c,
                    icon: AppIcons.speaker01,
                    title: loc.audioFxVirtualizer,
                    description: compact ? null : loc.audioFxVirtualizerDesc,
                    valueLabel: '${(s.virtualizerStrength * 100).round()}%',
                    value: s.virtualizerStrength,
                    min: 0,
                    max: 1,
                    onChanged: fx.setVirtualizer,
                  ),
                if (!compact) ...[
                  const SizedBox(height: 6),
                  AppButton.secondary(
                    label: loc.audioFxSaveAsPreset,
                    icon: AppIcons.bookmarkAdd01,
                    expand: true,
                    onPressed: () async {
                      final name = await AppDialog.input(
                        context,
                        title: loc.audioFxSaveAsPreset,
                        hint: loc.audioFxPresetNameHint,
                        confirmLabel: loc.audioFxSaveAsPreset,
                      );
                      if (name == null || name.isEmpty) return;
                      if (await fx.saveCurrentAsProfile(name) != null && context.mounted) {
                        AppNotification.success(loc.audioFxPresetSaved);
                      }
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _engineStatus(
      AppLocalizations loc, AudioFxService fx, AndroidFxColors c) {
    final mode = fx.engineMode;
    final String message;
    if (!fx.effectsSupported) {
      message = loc.audioFxStatusUnsupported;
    } else if (!fx.playerAttached || mode == 'idle') {
      message = loc.audioFxStatusWaitingPlayer;
    } else if (!fx.current.enabled) {
      message = loc.audioFxNotAtmos;
    } else if (fx.engineError case final String error when error.isNotEmpty) {
      message = loc.audioFxStatusFailed(error);
    } else if (!fx.supportsEffect('equalizer')) {
      message = loc.audioFxStatusUnsupported;
    } else if (!fx.supportsEffect('preamp') ||
        !fx.supportsEffect('virtualizer')) {
      message = loc.audioFxLimitedMode;
    } else {
      message = loc.audioFxNotAtmos;
    }

    return Container(
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppTokens.accentSoft,
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: AppTokens.accentBorder),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AppIcon(AppIcons.alert02,
              size: AppIconSize.sm, color: AppTokens.accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: AppTypography.caption.copyWith(color: c.fg, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }

  Widget _slider(
    AndroidFxColors c, {
    required Object icon,
    required String title,
    String? description,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required ValueChanged<double> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              AppIcon(icon, size: AppIconSize.inline, color: AppTokens.accent),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(title,
                      style: AppTypography.bodyStrong
                          .copyWith(color: c.fg, fontSize: 14))),
              Text(valueLabel,
                  style: TextStyle(
                      color: AppTokens.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700)),
            ],
          ),
          if (description != null)
            Padding(
              padding: const EdgeInsets.only(left: 27, top: 2),
              child: Text(description,
                  style: AppTypography.caption.copyWith(color: c.fgSub)),
            ),
          SliderTheme(
            data: SliderThemeData(
              trackHeight: 4,
              activeTrackColor: AppTokens.accent,
              inactiveTrackColor: c.fgSub.withValues(alpha: 0.25),
              thumbColor: AppTokens.accent,
              overlayColor: AppTokens.accent.withValues(alpha: 0.12),
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
            ),
            child: Slider(
                value: value.clamp(min, max),
                min: min,
                max: max,
                onChanged: onChanged),
          ),
        ],
      ),
    );
  }
}

class AndroidEqualizer extends StatelessWidget {
  final bool compact;
  final bool dark;

  const AndroidEqualizer({super.key, this.compact = false, this.dark = false});

  @override
  Widget build(BuildContext context) {
    final fx = context.watch<AudioFxService>();
    final s = fx.current;
    final centers = FxBands.centersFor(s.bandCount);
    final c = AndroidFxColors.of(dark);
    final height = compact ? 140.0 : 200.0;
    return Container(
      padding: const EdgeInsets.fromLTRB(6, 10, 6, 6),
      decoration: BoxDecoration(
        color: c.layer,
        borderRadius: BorderRadius.circular(AppRadius.lg),
        border: Border.all(color: c.stroke),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final band =
              ((constraints.maxWidth - 8) / s.bandCount).clamp(22.0, 46.0);
          final fits = band * s.bandCount <= constraints.maxWidth;
          final row = Row(
            mainAxisAlignment:
                fits ? MainAxisAlignment.spaceEvenly : MainAxisAlignment.start,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(s.bandCount, (i) {
              final v = i < s.bandGainsDb.length ? s.bandGainsDb[i] : 0.0;
              return _Band(
                width: band,
                height: height,
                label: FxBands.labelFor(centers[i]),
                value: v,
                colors: c,
                onChanged: (nv) => fx.setBandGain(i, nv),
                onReset: () => fx.setBandGain(i, 0),
              );
            }),
          );
          if (fits) return row;
          return SingleChildScrollView(
              scrollDirection: Axis.horizontal, child: row);
        },
      ),
    );
  }
}

class _Band extends StatelessWidget {
  final double width;
  final double height;
  final String label;
  final double value;
  final AndroidFxColors colors;
  final ValueChanged<double> onChanged;
  final VoidCallback onReset;

  const _Band({
    required this.width,
    required this.height,
    required this.label,
    required this.value,
    required this.colors,
    required this.onChanged,
    required this.onReset,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final zero = value.abs() < 0.05;
    return SizedBox(
      width: width,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            zero ? '0' : value.toStringAsFixed(0),
            style: TextStyle(
                color: zero ? colors.fgSub : palette.accent,
                fontSize: 10,
                fontWeight: FontWeight.w700),
          ),
          GestureDetector(
            onDoubleTap: onReset,
            child: SizedBox(
              height: height,
              child: RotatedBox(
                quarterTurns: -1,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 3,
                    thumbShape:
                        const RoundSliderThumbShape(enabledThumbRadius: 7),
                    overlayShape:
                        const RoundSliderOverlayShape(overlayRadius: 12),
                    activeTrackColor: palette.accent,
                    inactiveTrackColor: colors.fgSub.withValues(alpha: 0.25),
                    thumbColor: palette.accent,
                    overlayColor: palette.accent.withValues(alpha: 0.12),
                  ),
                  child: Slider(
                      value: value.clamp(-12.0, 12.0),
                      min: -12,
                      max: 12,
                      onChanged: onChanged),
                ),
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(label, style: TextStyle(color: colors.fgSub, fontSize: 9.5)),
        ],
      ),
    );
  }
}
