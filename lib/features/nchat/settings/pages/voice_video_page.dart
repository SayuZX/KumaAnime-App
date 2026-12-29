import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatSettingsKit.dart';

import '../widgets/preference.dart';

import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/messages/chatService.dart';

import '../widgets/capture_preview.dart';
import 'privacy_page.dart';

class NChatVoiceVideoPage extends StatelessWidget {
  const NChatVoiceVideoPage({super.key});
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final audio = {
      'noiseSuppression': l.nsNoiseSuppression,
      'echoCancellation': l.nsEchoCancellation,
      'autoGain': l.nsAutoGain,
      'reduceCallData': l.nsReduceCallData,
    };
    return SettingsPanel(
      title: l.nsVoiceVideo,
      keys: ['cameraFacing', 'cameraQuality', 'audioOutput', ...audio.keys],
      children: [
        NChatSettingsSection(
          label: l.ncCallVoice,
          children: [
            Preference(
              'audioOutput',
              l.nsAudioOutput,
              options: {
                'auto': l.nsAuto,
                'earpiece': l.nsEarpiece,
                'speaker': l.ncCallSpeaker,
                'bluetooth': l.nsBluetooth,
              },
            ),
            ...switches(audio),
          ],
        ),
        NChatSettingsSection(
          label: l.ncCallVideo,
          children: [
            Preference(
              'cameraFacing',
              l.nsCameraFacing,
              options: {'user': l.nsFront, 'environment': l.nsBack},
            ),
            Preference(
              'cameraQuality',
              l.nsCameraQuality,
              options: {
                0: l.nsAuto,
                1: l.nsResolution(360),
                2: l.nsResolution(720),
                3: l.nsResolution(1080),
              },
            ),
          ],
        ),
        if (FirebaseBootstrap.supportsMobile) const CapturePreview(),
        if (ChatService.instance.available)
          NChatSettingsSection(
            children: [
              NChatSettingsRow(
                label: l.nchatAccountPrivacy,
                icon: AppIcons.lock,
                onTap: () =>
                    NChatRoutes.push<void>(context, const NChatPrivacyPage()),
              ),
            ],
          ),
      ],
    );
  }
}
