import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/core/audio/fx/audioFxSettings.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/bottomSheets/audioOutputSheet.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:kumaanime/ui/models/widgets/audio/equalizerEditor.dart';
import 'package:kumaanime/ui/models/widgets/player/audioFxPanel.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class AudioSetting extends StatelessWidget {
  const AudioSetting({super.key, this.embedded = false});
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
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
    final output = context.select<AudioProvider, String?>(
      (p) => p.selectedDevice?.name,
    );
    final profile = fx.profileById(id);
    return SettingsDetail(
      title: l.settingsAudio,
      embedded: embedded,
      children: [
        FluentOverline(l.audioSettingsTitle),
        SettingsRows(
          children: [
            SettingsRow(
              icon: AppIcons.speaker,
              tone: colors.sky,
              title: l.audioFxActiveDevice,
              detail: output ?? l.audioDeviceDefault,
              onTap: () => AudioOutputSheet.show(context),
            ),
            SettingsSwitch(
              icon: AppIcons.audioWave01,
              tone: colors.iris,
              title: l.audioFxEnable,
              detail: fx.effectsSupported
                  ? l.audioFxEnableDesc
                  : l.audioFxStatusUnsupported,
              value: enabled,
              onChanged: fx.effectsSupported ? fx.setEnabled : null,
            ),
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
                              if (confirmed) await fx.deleteProfile(profile.id);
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
                      if (await fx.saveCurrentAsProfile(name) != null && context.mounted) {
                        AppNotification.success(l.audioFxPresetSaved);
                      }
                    },
            ),
          ],
        ),
        FluentOverline(l.audioFxEqualizer),
        const _Effects(),
        const SizedBox(height: AppSpacing.md),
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
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.audioFxResetAll, () async {
          if (await fx.resetAll() && context.mounted) {
            AppNotification.success(l.audioFxResetDone);
          }
        }),
      ],
    );
  }
}

class _Effects extends StatelessWidget {
  const _Effects();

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
        const Padding(padding: AppSpacing.cardInsets, child: EqualizerEditor()),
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
