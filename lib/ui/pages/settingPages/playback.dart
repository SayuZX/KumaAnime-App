import 'dart:io';

import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/features/settings/controllers/settings_save.dart';
import 'package:kumaanime/core/data/types.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/settings/widgets/preference_controls.dart';
import 'package:kumaanime/features/settings/widgets/settings_rows.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/models/widgets/player/playerUtils.dart';
import 'package:kumaanime/ui/models/widgets/player/squigglySlider.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/ui/pages/settingPages/subtitle.dart';
import 'package:material_ui/material_ui.dart';

class PlaybackSetting extends StatefulWidget {
  const PlaybackSetting({
    super.key,
    this.fromWatchPage = false,
    this.embedded = false,
    this.android = false,
  });
  final bool fromWatchPage;
  final bool embedded;
  final bool android;

  @override
  State<PlaybackSetting> createState() => _PlaybackSettingState();
}

class _PlaybackSettingState extends State<PlaybackSetting> {
  static const _keys = [
    'hardwareAcceleration',
    'bufferSizeMs',
    'resumePlayback',
    'autoPlayNext',
    'autoPlayCountdown',
    'playerOrientation',
    'skipDuration',
    'megaSkipDuration',
    'enableMegaSkip',
    'enableSuperSpeeds',
    'doubleTapToSkip',
    'enablePipOnMinimize',
    'autoOpEdSkip',
    'enableHoldToSpeedUp',
    'enablePlayerGestures',
    'seekbarStyle',
  ];
  static const _qualities = {
    '1080p': '1080p',
    '720p': '720p',
    '480p': '480p',
    '360p': '360p',
  };

  @override
  void initState() {
    super.initState();
    if (widget.fromWatchPage) restoreAppViewport();
  }

  Future<void> _write(SettingsModal settings) async {
    if (!await saveSettings(settings)) return;
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final s = currentUserSettings;
    final style = seekbarStyleFromString(s?.seekbarStyle);
    final styles = {
      SeekbarStyle.standard: l.novaSettingsStandard,
      SeekbarStyle.wavy: l.novaSettingsWavy,
      SeekbarStyle.thick: l.novaSettingsThick,
      SeekbarStyle.circular: l.novaSettingsCircular,
      SeekbarStyle.simple: l.novaSettingsSimple,
    };
    return SettingsDetail(
      title: l.novaSettingsVideo,
      embedded: widget.embedded,
      children: [
        FluentOverline(l.pbPlayback),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.cpu,
              tone: colors.sky,
              title: l.pbHardwareAcceleration,
              detail: l.pbHardwareAccelerationDesc,
              value: s?.hardwareAcceleration ?? true,
              onChanged: (v) => _write(SettingsModal(hardwareAcceleration: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.time01,
              tone: colors.iris,
              title: l.pbResumePlayback,
              detail: l.pbResumePlaybackDesc,
              value: s?.resumePlayback ?? true,
              onChanged: (v) => _write(SettingsModal(resumePlayback: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.next,
              tone: colors.success,
              title: l.pbAutoPlayNext,
              value: s?.autoPlayNext ?? true,
              onChanged: (v) => _write(SettingsModal(autoPlayNext: v)),
            ),
            PreferenceSlider(
              icon: AppIcons.timer01,
              title: l.pbAutoPlayCountdown,
              value: (s?.autoPlayCountdown ?? 10).toDouble(),
              min: 3,
              max: 30,
              unit: 's',
              onCommit: (v) => _write(SettingsModal(autoPlayCountdown: v)),
            ),
            PreferenceSlider(
              icon: AppIcons.hourglass,
              title: l.pbBufferSize,
              value: (s?.bufferSizeMs ?? 120000) / 1000,
              min: 30,
              max: 300,
              unit: 's',
              onCommit: (v) => _write(SettingsModal(bufferSizeMs: v * 1000)),
            ),
            PreferenceChoice(
              icon: AppIcons.rotate01,
              tone: colors.iris,
              title: l.pbScreenOrientation,
              selected: s?.playerOrientation ?? 'auto',
              choices: {
                'auto': l.genDnsAuto,
                'landscape': l.novaSettingsLandscape,
                'portrait': l.novaSettingsPortrait,
              },
              onChanged: (v) => _write(SettingsModal(playerOrientation: v)),
            ),
            if (widget.android)
              PreferenceChoice(
                icon: AppIcons.hdd,
                tone: colors.sky,
                title: l.pbPreferredQuality,
                description: l.pbPreferredQualityDesc,
                choices: _qualities,
                selected: s?.preferredQuality ?? '720p',
                onChanged: (v) => _write(SettingsModal(preferredQuality: v)),
              ),
          ],
        ),
        FluentOverline(l.plrPlayer),
        SettingsRows(
          children: [
            SettingsRow(
              icon: AppIcons.subtitle,
              tone: colors.sky,
              title: l.plrSubtitleSettings,
              detail: l.plrCustomizeSubtitles,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SubtitleSettingPage(
                    android: widget.android,
                    fromWatchPage: widget.android && widget.fromWatchPage,
                  ),
                ),
              ),
            ),
            SettingsRow(
              icon: AppIcons.slidersHorizontal,
              tone: colors.iris,
              title: l.plrSeekbarStyle,
              detail: styles[style],
              onTap: () => _pickStyle(l, styles, style),
            ),
            SettingsSwitch(
              icon: AppIcons.zap,
              tone: colors.warning,
              title: l.plrAutoOpEdSkip,
              detail: l.plrAutoOpEdSkipDesc,
              value: s?.autoOpEdSkip ?? false,
              onChanged: (v) => _write(SettingsModal(autoOpEdSkip: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.goForward10Sec,
              tone: colors.success,
              title: l.plrShowSkipButton,
              detail: l.plrShowSkipButtonDesc(s?.megaSkipDuration ?? 85),
              value: s?.enableMegaSkip ?? true,
              onChanged: (v) => _write(SettingsModal(enableMegaSkip: v)),
            ),
            PreferenceSlider(
              icon: AppIcons.goForward10Sec,
              title: l.plrSkipDuration,
              value: (s?.skipDuration ?? 10).toDouble(),
              min: 5,
              max: 50,
              unit: 's',
              onCommit: (v) => _write(SettingsModal(skipDuration: v)),
            ),
            PreferenceSlider(
              icon: AppIcons.goForward10Sec,
              title: l.plrMegaSkipDuration,
              value: (s?.megaSkipDuration ?? 85).toDouble(),
              min: 20,
              max: 150,
              unit: 's',
              onCommit: (v) => _write(SettingsModal(megaSkipDuration: v)),
            ),
          ],
        ),
        FluentOverline(l.pbControlsGestures),
        SettingsRows(
          children: [
            SettingsSwitch(
              icon: AppIcons.touch01,
              tone: colors.iris,
              title: l.plrHoldToSpeedUp,
              detail: l.plrHoldToSpeedUpDesc,
              value: s?.enableHoldToSpeedUp ?? true,
              onChanged: (v) => _write(SettingsModal(enableHoldToSpeedUp: v)),
            ),
            if (widget.android || Platform.isIOS) ...[
              SettingsSwitch(
                icon: AppIcons.smartPhone01,
                tone: colors.sky,
                title: l.plrPlayerGestures,
                detail: l.plrPlayerGesturesDesc,
                value: s?.enablePlayerGestures ?? false,
                onChanged: (v) =>
                    _write(SettingsModal(enablePlayerGestures: v)),
              ),
              SettingsSwitch(
                icon: AppIcons.goForward10Sec,
                tone: colors.success,
                title: l.plrDoubleTapToSeek,
                detail: l.plrDoubleTapToSeekDesc(s?.skipDuration ?? 10),
                value: s?.doubleTapToSkip ?? true,
                onChanged: (v) => _write(SettingsModal(doubleTapToSkip: v)),
              ),
            ],
            SettingsSwitch(
              icon: AppIcons.fire,
              tone: colors.peach,
              title: l.plrEnableSuperSpeeds,
              detail: l.plrEnableSuperSpeedsDesc,
              value: s?.enableSuperSpeeds ?? false,
              onChanged: (v) => _write(SettingsModal(enableSuperSpeeds: v)),
            ),
            SettingsSwitch(
              icon: AppIcons.pictureInPictureOn,
              tone: colors.sky,
              title: l.plrAutoPip,
              detail: l.plrAutoPipDesc,
              value: s?.enablePipOnMinimize ?? false,
              onChanged: (v) => _write(SettingsModal(enablePipOnMinimize: v)),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.lg),
        resetCategoryButton(context, l.pbResetPlayback, () async {
          if (!await saveSettings(SettingsModal(), reset: [
            ..._keys,
            if (widget.android) 'preferredQuality',
          ])) return;
          if (!mounted) return;
          setState(() {});
          AppNotification.success(l.pbPlaybackReset);
        }),
      ],
    );
  }

  Future<void> _pickStyle(
    AppLocalizations l,
    Map<SeekbarStyle, String> styles,
    SeekbarStyle current,
  ) async {
    final accent = context.appColors.accent;
    final selected = await AppBottomSheet.show<SeekbarStyle>(
      context,
      title: l.plrSeekbarStyle,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final entry in styles.entries)
              AppSheetOption(
                label: entry.value,
                selected: current == entry.key,
                trailing: SizedBox(
                  width: 64,
                  height: 24,
                  child: SeekbarStylePreview(
                    style: entry.key,
                    activeColor: accent,
                  ),
                ),
                onTap: () => Navigator.of(sheet).pop(entry.key),
              ),
          ],
        ),
      ),
    );
    if (selected != null && selected != current && mounted) {
      await _write(SettingsModal(seekbarStyle: selected.name));
    }
  }
}
