import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/audio/models/audio_device.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/providers/audio_provider.dart';
import 'package:kumaanime/ui/models/widgets/player/audioFxPanel.dart';
import 'package:provider/provider.dart';

class AudioOutputSheet extends StatelessWidget {
  const AudioOutputSheet({super.key});

  static void show(BuildContext context) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTokens.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => const AudioOutputSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final audioProvider = Provider.of<AudioProvider>(context);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.85,
        maxWidth: 520,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Drag handle
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: palette.textSub.withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Sheet Title Row
          Row(
            children: [
              AppIcon(AppIcons.volumeHigh, color: palette.accent, size: AppIconSize.nav),
              const SizedBox(width: 10),
              Text(
                loc.audioSettingsTitle,
                style: TextStyle(
                  color: palette.text,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: () => audioProvider.resetToDefault(),
                icon: AppIcon(AppIcons.refresh, size: AppIconSize.xs, color: palette.accent),
                label: Text(
                  loc.audioResetDefault,
                  style: TextStyle(color: palette.accent, fontSize: 12, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Scrollable Content
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Follow Windows Default Switch
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    decoration: BoxDecoration(
                      color: palette.layer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                loc.audioDeviceFollowWindows,
                                style: TextStyle(
                                  color: palette.text,
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Switch(
                          value: audioProvider.isAutoFollowDefault,
                          activeTrackColor: palette.accent,
                          onChanged: (val) => audioProvider.setAutoFollowDefault(val),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Volume Slider & Mute Row
                  Text(
                    loc.audioVolume,
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: palette.layer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => audioProvider.toggleMute(),
                          icon: AppIcon(
                            audioProvider.isMuted || audioProvider.volume == 0
                                ? AppIcons.volumeOff
                                : AppIcons.volumeHigh,
                            color: audioProvider.isMuted ? Colors.redAccent : palette.accent,
                            size: AppIconSize.md,
                          ),
                        ),
                        Expanded(
                          child: Slider(
                            value: audioProvider.isMuted ? 0.0 : audioProvider.volume,
                            min: 0.0,
                            max: 1.0,
                            activeColor: palette.accent,
                            inactiveColor: palette.layer,
                            onChanged: (val) => audioProvider.setVolume(val),
                          ),
                        ),
                        Text(
                          "${(audioProvider.isMuted ? 0 : (audioProvider.volume * 100)).toInt()}%",
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Audio Sync Delay Adjuster
                  Text(
                    loc.audioSync,
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: palette.layer,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
                    ),
                    child: Row(
                      children: [
                        AppIcon(AppIcons.time04, color: palette.textSub, size: AppIconSize.md),
                        Expanded(
                          child: Slider(
                            value: audioProvider.audioSyncDelayMs.toDouble(),
                            min: -2000.0,
                            max: 2000.0,
                            divisions: 80,
                            activeColor: palette.accent,
                            inactiveColor: palette.layer,
                            onChanged: (val) => audioProvider.setAudioSyncDelay(val.toInt()),
                          ),
                        ),
                        Text(
                          "${audioProvider.audioSyncDelayMs >= 0 ? '+' : ''}${audioProvider.audioSyncDelayMs} ms",
                          style: TextStyle(
                            color: palette.text,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Kuma Audio FX quick controls
                  Text(
                    loc.audioFxTitle,
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const AudioFxPanel(compact: true),
                  const SizedBox(height: 16),

                  // Devices List Header
                  Text(
                    loc.audioDevice,
                    style: TextStyle(
                      color: palette.text,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),

                  if (audioProvider.devices.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: Text(
                          loc.audioNoDevices,
                          style: TextStyle(color: palette.textSub, fontSize: 13),
                        ),
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      itemCount: audioProvider.devices.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final device = audioProvider.devices[index];
                        final isSelected = audioProvider.selectedDevice?.id == device.id ||
                            (audioProvider.isAutoFollowDefault && device.isDefault);

                        String statusText = loc.audioStatusConnected;
                        if (device.isDefault) {
                          statusText = loc.audioStatusDefault;
                        } else if (device.status == AudioDeviceStatus.disconnected) {
                          statusText = loc.audioStatusDisconnected;
                        }

                        return GestureDetector(
                          onTap: () => audioProvider.selectDevice(device),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? palette.accent.withValues(alpha: 0.12)
                                  : palette.layer,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: isSelected
                                    ? palette.accent
                                    : Colors.white.withValues(alpha: 0.05),
                              ),
                            ),
                            child: Row(
                              children: [
                                AppIcon(
                                  device.icon,
                                  color: isSelected ? palette.accent : palette.textSub,
                                  size: AppIconSize.md,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        device.name,
                                        style: TextStyle(
                                          color: isSelected ? palette.accent : palette.text,
                                          fontSize: 13.5,
                                          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                        ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        statusText,
                                        style: TextStyle(
                                          color: device.isDefault
                                              ? palette.accent
                                              : palette.textSub,
                                          fontSize: 11,
                                          fontWeight: device.isDefault ? FontWeight.bold : FontWeight.normal,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (isSelected)
                                  AppIcon(
                                    AppIcons.checkmarkCircle02,
                                    color: palette.accent,
                                    size: AppIconSize.md,
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
