import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:provider/provider.dart';
import 'package:kumaanime/core/audio/fx/audioFxService.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/settings/settingsDetail.dart';
import 'package:kumaanime/ui/android/kit/androidAudioFxPanel.dart';

class AndroidAudioPage extends StatelessWidget {
  const AndroidAudioPage({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final enabled = context.select<AudioFxService, bool>(
      (fx) => fx.autoProfileEnabled,
    );
    final fx = context.read<AudioFxService>();

    return SettingsDetail(
      title: loc.settingsAudio,
      children: [
        const SizedBox(height: AppSpacing.md),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: AppSurface(
            border: false,
            padding: AppSpacing.cardInsets,
            child: AndroidAudioFxPanel(),
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        FluentTileGroup(
          children: [
            FluentSwitchTile(
              icon: AppIcons.sparkles,
              title: loc.audioFxAutoProfile,
              description: loc.audioFxAutoProfileDesc,
              value: enabled,
              onChanged: (v) => fx.setAutoProfileEnabled(v),
            ),
          ],
        ),
        const SizedBox(height: 24),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
          child: AppButton.secondary(
            label: loc.audioFxResetAll,
            icon: AppIcons.refresh,
            expand: true,
            onPressed: () async {
              if (await fx.resetAll() && context.mounted) {
                AppNotification.success(loc.audioFxResetDone);
              }
            },
          ),
        ),
      ],
    );
  }
}
