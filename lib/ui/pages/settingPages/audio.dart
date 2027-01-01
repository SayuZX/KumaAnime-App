import 'dart:io';

import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/audio/audio_text.dart';
import 'package:kumaanime/features/audio/spatial_settings.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidAudioFxPanel.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/bottomSheets/audioOutputSheet.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:kumaanime/ui/models/widgets/audio/equalizerEditor.dart';
import 'package:kumaanime/ui/models/widgets/player/audioFxPanel.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/ui/pages/settingPages/playback.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AudioSetting extends StatelessWidget {
  const AudioSetting({super.key, this.embedded = false, this.android = false});

  final bool embedded;
  final bool android;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = AudioText.of(context);
    final colors = context.appColors;
    final mobile = android || Platform.isIOS;
    final output = mobile
        ? null
        : context.select<AudioProvider, String?>(
            (provider) => provider.selectedDevice?.name,
          );
    void open(_Section section) =>
        openAudioPage(context, _FxSettings(section, android));
    return SettingsDetail(
      title: text.title,
      embedded: embedded,
      children: [
        const SizedBox(height: AppSpacing.md),
        SpatialAudioObserver(
          builder: (context, spatial) => SettingsRows(
            children: [
              SettingsRow(
                icon: AppIcons.headphones,
                tone: colors.iris,
                title: text.spatial,
                detail:
                    '${text.preset(spatial.preset)} · ${text.status(spatial.status)}',
                onTap: () => openAudioPage(context, const SpatialAudioPage()),
              ),
              SettingsRow(
                icon: AppIcons.speaker,
                tone: colors.sky,
                title: text.output,
                detail: mobile
                    ? text.device(spatial.capabilities)
                    : output ?? l.audioDeviceDefault,
                onTap: mobile
                    ? () => openAudioPage(context, _SystemOutput(android))
                    : () => AudioOutputSheet.show(context),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        SettingsRows(
          children: [
            SettingsRow(
              icon: AppIcons.slidersHorizontal,
              tone: colors.sky,
              title: l.audioFxEqualizer,
              detail: '${l.audioFxProfiles} · ${l.audioFxPreamp}',
              onTap: () => openEqualizerPage(context, android: android),
            ),
            SettingsRow(
              icon: AppIcons.audioWave01,
              tone: colors.iris,
              title: text.effects,
              detail: '${l.audioFxDialogue} · ${l.audioFxVirtualizer}',
              onTap: () => open(_Section.effects),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        SettingsRows(
          children: [
            SettingsRow(
              icon: AppIcons.playCircle,
              tone: colors.success,
              title: text.playback,
              detail: '${l.pbResumePlayback} · ${l.pbAutoPlayNext}',
              onTap: () =>
                  openAudioPage(context, PlaybackSetting(android: android)),
            ),
            SettingsRow(
              icon: AppIcons.settings02,
              tone: colors.textSub,
              title: text.advanced,
              detail: '${l.audioFxAutoProfile} · ${l.audioFxDeviceMemory}',
              onTap: () => open(_Section.advanced),
            ),
          ],
        ),
      ],
    );
  }
}

class _SystemOutput extends StatelessWidget {
  const _SystemOutput(this.android);
  final bool android;

  @override
  Widget build(BuildContext context) {
    final text = AudioText.of(context);
    final colors = context.appColors;
    final l = AppLocalizations.of(context);
    return SpatialAudioObserver(
      builder: (context, service) {
        final caps = service.capabilities;
        return SettingsDetail(
          title: text.output,
          children: [
            FluentOverline(text.currentOutput),
            SettingsRows(
              children: [
                SettingsRow(
                  icon: caps.route == 'bluetooth'
                      ? AppIcons.bluetooth
                      : AppIcons.speaker,
                  tone: colors.sky,
                  title: text.device(caps),
                  detail: text.managed,
                ),
                SettingsRow(
                  icon: AppIcons.audioWave01,
                  tone: colors.iris,
                  title: text.sourceLabel,
                  detail: [
                    text.source(service.source),
                    if (caps.rate > 0) '${caps.rate} Hz',
                    if (caps.channels > 0) '${caps.channels} ch',
                  ].join(' · '),
                ),
                if (!android)
                  SettingsRow(
                    icon: AppIcons.volumeHigh,
                    title: l.audioSettingsTitle,
                    detail: '${l.audioVolume} · ${l.audioSync}',
                    onTap: () => AudioOutputSheet.show(context),
                  ),
              ],
            ),
            if (caps.systemSpatial)
              Padding(
                padding: AppSpacing.cardInsets,
                child: Text(
                  text.systemSpatial,
                  style: colors.typography.bodySub,
                ),
              ),
          ],
        );
      },
    );
  }
}

Future<void> openEqualizerPage(BuildContext context, {required bool android}) =>
    openAudioPage(context, _FxSettings(_Section.equalizer, android));

enum _Section { equalizer, effects, advanced }

class _FxSettings extends StatelessWidget {
  const _FxSettings(this.section, this.android);
  final _Section section;
  final bool android;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final text = AudioText.of(context);
    final colors = context.appColors;
    final fx = context.read<AudioFxService>();
    final (enabled, id, auto, memory) = context
        .select<AudioFxService, (bool, String, bool, bool)>(
          (fx) => (
            fx.current.enabled,
            fx.current.profileId,
            fx.autoProfileEnabled,
            fx.perDeviceMemoryEnabled,
          ),
        );
    final profiles = context.select((AudioFxService fx) => fx.profiles);
    final profile = fx.profileById(id);
    final supported = context.select<AudioFxService, String>((fx) {
      if (!fx.effectsSupported) return l.audioFxStatusUnsupported;
      if (!android) return l.audioFxEnableDesc;
      if (!fx.playerAttached || fx.engineMode == 'idle')
        return l.audioFxStatusWaitingPlayer;
      if (fx.engineError case final String error when error.isNotEmpty)
        return l.audioFxStatusFailed(error);
      if (!fx.supportsEffect('equalizer')) return l.audioFxStatusUnsupported;
      if (!fx.supportsEffect('preamp') || !fx.supportsEffect('virtualizer'))
        return l.audioFxLimitedMode;
      return l.audioFxNotAtmos;
    });
    return SettingsDetail(
      title: switch (section) {
        _Section.equalizer => l.audioFxEqualizer,
        _Section.effects => text.effects,
        _Section.advanced => text.advanced,
      },
      children: [
        FluentOverline(l.audioFxTitle),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.audioWave01,
              tone: colors.iris,
              title: l.audioFxEnable,
              detail: supported,
              value: enabled,
              onChanged: fx.effectsSupported ? fx.setEnabled : null,
            ),
            if (section == _Section.advanced)
              SettingsSwitch(
                icon: AppIcons.sparkles,
                tone: colors.success,
                title: l.audioFxAutoProfile,
                detail: l.audioFxAutoProfileDesc,
                value: auto,
                onChanged: fx.setAutoProfileEnabled,
              ),
          ],
        ),
        if (section == _Section.equalizer) ...[
          FluentOverline(l.audioFxProfiles),
          SettingsRows(
            children: [
              SettingsRow(
                icon: AppIcons.headphones,
                tone: colors.sky,
                title: l.audioFxActiveProfile,
                detail: profile == null
                    ? l.audioFxCustomProfile
                    : audioFxProfileName(l, profile),
                trailing: Text(
                  enabled ? l.audioFxOn : l.audioFxOff,
                  style: colors.typography.caption,
                ),
              ),
              Padding(
                padding: AppSpacing.cardInsets,
                child: Wrap(
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.sm,
                  children: [
                    for (final profile in profiles)
                      FluentChip(
                        label: audioFxProfileName(l, profile),
                        selected: profile.id == id,
                        icon: profile.isBuiltIn ? null : AppIcons.user,
                        onTap: enabled
                            ? () => fx.selectProfile(profile.id)
                            : null,
                        onLongPress: profile.isBuiltIn
                            ? null
                            : () async {
                                final confirmed = await AppDialog.confirm(
                                  context,
                                  title: l.audioFxDeletePreset,
                                  body: audioFxProfileName(l, profile),
                                  cancelLabel: l.stgCancel,
                                  confirmLabel: l.audioFxDeletePreset,
                                  danger: true,
                                );
                                if (confirmed)
                                  await fx.deleteProfile(profile.id);
                              },
                      ),
                  ],
                ),
              ),
              SettingsRow(
                icon: AppIcons.bookmarkAdd01,
                tone: colors.success,
                title: l.audioFxSaveAsPreset,
                onTap: !enabled
                    ? null
                    : () async {
                        final name = await AppDialog.input(
                          context,
                          title: l.audioFxSaveAsPreset,
                          hint: l.audioFxPresetNameHint,
                          confirmLabel: l.audioFxSaveAsPreset,
                        );
                        if (name == null || name.isEmpty) return;
                        if (await fx.saveCurrentAsProfile(name) != null &&
                            context.mounted) {
                          AppNotification.success(l.audioFxPresetSaved);
                        }
                      },
              ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.md),
        if (section != _Section.advanced)
          _Effects(equalizer: section == _Section.equalizer, android: android)
        else ...[
          SettingsRows(
            children: [
              SettingsSwitch(
                icon: AppIcons.database,
                tone: colors.iris,
                title: l.audioFxDeviceMemory,
                detail: l.audioFxDeviceMemoryDesc,
                value: memory,
                onChanged: fx.setPerDeviceMemoryEnabled,
              ),
              if (memory) const _Devices(),
            ],
          ),
          FluentOverline(
            text.id ? 'Data audio terakhir' : 'Last reported audio',
          ),
          SpatialAudioObserver(
            builder: (context, service) {
              final caps = service.capabilities;
              return SettingsRows(
                children: [
                  SettingsRow(
                    icon: AppIcons.headphones,
                    tone: colors.sky,
                    title: text.device(caps),
                    detail:
                        '${text.source(service.source)} · ${text.status(service.status)}',
                  ),
                  if (caps.rate > 0 || caps.channels > 0 || caps.underruns > 0)
                    SettingsRow(
                      icon: AppIcons.audioWave01,
                      tone: colors.iris,
                      title: text.id ? 'Input pemroses' : 'Processor input',
                      detail: [
                        if (caps.rate > 0) '${caps.rate} Hz',
                        if (caps.channels > 0)
                          '${caps.channels} ${text.id ? 'kanal' : 'ch'}',
                        '${text.id ? 'Buffer kosong' : 'Underruns'}: ${caps.underruns}',
                      ].join(' · '),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: AppSpacing.lg),
          resetCategoryButton(context, l.audioFxResetAll, () async {
            if (await fx.resetAll() && context.mounted) {
              AppNotification.success(l.audioFxResetDone);
            }
          }),
        ],
      ],
    );
  }
}

class _Effects extends StatelessWidget {
  const _Effects({required this.equalizer, required this.android});
  final bool equalizer;
  final bool android;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final fx = context.watch<AudioFxService>();
    final settings = fx.current;
    bool enabled(String effect) =>
        settings.enabled && fx.supportsEffect(effect);
    return SettingsRows(
      indent: AppSpacing.lg,
      children: [
        if (equalizer) ...[
          Padding(
            padding: AppSpacing.cardInsets,
            child: Wrap(
              spacing: AppSpacing.sm,
              runSpacing: AppSpacing.sm,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l.audioFxBandCount,
                  style: context.appColors.typography.body,
                ),
                for (final count in FxBands.supportedCounts)
                  FluentChip(
                    label: '$count',
                    selected: settings.bandCount == count,
                    enabled: enabled('equalizer'),
                    onTap: () => fx.setBandCount(count),
                  ),
              ],
            ),
          ),
          Padding(
            padding: AppSpacing.cardInsets,
            child: android
                ? IgnorePointer(
                    ignoring: !enabled('equalizer'),
                    child: Opacity(
                      opacity: enabled('equalizer') ? 1 : .45,
                      child: const AndroidEqualizer(),
                    ),
                  )
                : const EqualizerEditor(),
          ),
          FluentSliderTile(
            icon: AppIcons.volumeHigh,
            title: l.audioFxPreamp,
            valueLabel: '${settings.preampDb.toStringAsFixed(1)} dB',
            value: settings.preampDb,
            min: -12,
            max: 12,
            enabled: enabled('preamp'),
            onChanged: fx.setPreamp,
          ),
        ] else ...[
          FluentSliderTile(
            icon: AppIcons.mic01,
            title: l.audioFxDialogue,
            description: l.audioFxDialogueDesc,
            valueLabel: '${(settings.dialogueEnhance * 100).round()}%',
            value: settings.dialogueEnhance,
            min: 0,
            max: 1,
            enabled: enabled('dialogue'),
            onChanged: fx.setDialogue,
          ),
          FluentSliderTile(
            icon: AppIcons.headphones,
            title: l.audioFxVirtualizer,
            description: l.audioFxVirtualizerDesc,
            valueLabel: '${(settings.virtualizerStrength * 100).round()}%',
            value: settings.virtualizerStrength,
            min: 0,
            max: 1,
            enabled: enabled('virtualizer'),
            onChanged: fx.setVirtualizer,
          ),
        ],
      ],
    );
  }
}

class _Devices extends StatelessWidget {
  const _Devices();

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final fx = context.read<AudioFxService>();
    final devices = context.select<AudioFxService, List<String>>(
      (fx) => fx.deviceMemory.keys.toList(),
    );
    final active = context.select<AudioFxService, String>(
      (fx) => fx.activeDeviceKey,
    );
    if (devices.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FluentOverline(l.audioFxSavedDevices),
        for (final key in devices)
          SettingsRow(
            icon: AppIcons.speaker,
            title: key == 'default'
                ? l.audioDeviceDefault
                : key.substring(key.indexOf(':') + 1),
            selected: active == key,
            trailing: active == key
                ? AppIcon(AppIcons.tick02, color: context.appColors.accent)
                : AppIconButton(
                    icon: AppIcons.delete02,
                    tooltip: l.audioFxForgetDevice,
                    onPressed: () => fx.forgetDevice(key),
                  ),
          ),
      ],
    );
  }
}
