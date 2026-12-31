import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, TargetPlatform;
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/session/call_native.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

String roomShareQuality(AppLocalizations loc, int quality) => switch (quality) {
  0 => '${loc.ahDataSaver} · 360p / 15 FPS',
  1 => '${loc.novaSettingsStandard} · 480p / 24 FPS',
  2 => '${loc.ncmHd} · 720p / 30 FPS',
  3 => '${loc.ntRoomFullHd} · 1080p / 30 FPS',
  4 => '${loc.ntRoomUltra} · 1080p / 60 FPS',
  _ => throw RangeError.range(quality, 0, 4),
};

enum _ShareAction { pause, stop }

Future<({int quality, bool audio})?> chooseTogetherShare(
  BuildContext context, {
  required int maxQuality,
  required int initialQuality,
  required bool canShareAudio,
}) async {
  final loc = AppLocalizations.of(context);
  if (!CallNative.canShowMedia) {
    AppNotification.warning(loc.ntRoomUnavailable);
    return null;
  }
  var selection = initialQuality.clamp(0, maxQuality);
  var audio = false;
  return AppBottomSheet.show<({int quality, bool audio})>(
    context,
    title: loc.grPresent,
    child: StatefulBuilder(
      builder: (sheet, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(loc.ntRoomPrivacy),
          const SizedBox(height: AppSpacing.sm),
          Text(
            defaultTargetPlatform == TargetPlatform.iOS
                ? loc.ntRoomAppleCapture
                : loc.ntRoomAndroidCapture,
          ),
          if (canShareAudio)
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: Text(loc.ntRoomAudio),
              subtitle: Text(
                '${loc.ntRoomAudioHint} ${loc.ntRoomAudioWarning}',
              ),
              value: audio,
              onChanged: (value) => update(() => audio = value),
            ),
          const SizedBox(height: AppSpacing.lg),
          Text(loc.ntRoomQuality, style: sheet.appColors.typography.bodyStrong),
          const SizedBox(height: AppSpacing.sm),
          for (var q = 0; q <= maxQuality; q++)
            AppSheetOption(
              label: roomShareQuality(loc, q),
              selected: selection == q,
              onTap: () => update(() => selection = q),
            ),
          ListenableBuilder(
            listenable: DeviceProtection.instance,
            builder: (_, _) => AppButton.primary(
              icon: AppIcons.tv01,
              label: loc.grPresent,
              onPressed: CallNative.canShowMedia
                  ? () =>
                        Navigator.pop(sheet, (quality: selection, audio: audio))
                  : null,
            ),
          ),
        ],
      ),
    ),
  );
}

Future<void> showTogetherShare(BuildContext context, RoomCall call) async {
  if (!call.room.together || !call.ready || call.changingVideo) return;
  final loc = AppLocalizations.of(context);
  if (!call.sharing) {
    if (!call.canShare) {
      AppNotification.warning(loc.ntRoomUnavailable);
      return;
    }
    final choice = await chooseTogetherShare(
      context,
      maxQuality: call.maxShareQuality,
      initialQuality: call.shareQuality,
      canShareAudio: call.canShareAudio,
    );
    if (choice == null ||
        !context.mounted ||
        !call.ready ||
        call.changingVideo ||
        call.sharing)
      return;
    if (!call.canShare ||
        choice.quality > call.maxShareQuality ||
        choice.audio && !call.canShareAudio) {
      AppNotification.warning(loc.ntRoomUnavailable);
      return;
    }
    final ok = await call.share(
      quality: choice.quality,
      internalAudio: choice.audio,
    );
    if (context.mounted && call.ready && (!ok || !call.sharing))
      AppNotification.warning(loc.ntRoomShareFailed);
    return;
  }
  final paused = call.sharePaused;
  final result = await AppBottomSheet.show<_ShareAction>(
    context,
    title: paused ? loc.ntRoomPaused : loc.directSharing,
    child: Builder(
      builder: (sheet) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(roomShareQuality(loc, call.shareQuality)),
          const SizedBox(height: AppSpacing.md),
          AppButton.secondary(
            label: paused ? loc.ntRoomResume : loc.ntRoomPause,
            icon: paused ? AppIcons.play : AppIcons.pause,
            onPressed: () => Navigator.pop(sheet, _ShareAction.pause),
          ),
          const SizedBox(height: AppSpacing.sm),
          AppButton.danger(
            label: loc.grStopPresent,
            icon: AppIcons.tv01,
            onPressed: () => Navigator.pop(sheet, _ShareAction.stop),
          ),
        ],
      ),
    ),
  );
  if (result == null ||
      !context.mounted ||
      !call.ready ||
      call.changingVideo ||
      !call.sharing)
    return;
  if (result == _ShareAction.pause && paused != call.sharePaused) return;
  final ok = result == _ShareAction.pause
      ? await call.pauseShare()
      : await call.share();
  if (!ok && context.mounted && call.ready)
    AppNotification.warning(loc.directVideoError);
}

class RoomShareIndicator extends StatelessWidget {
  const RoomShareIndicator({
    super.key,
    required this.call,
    required this.manage,
  });
  final RoomCall call;
  final VoidCallback manage;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final paused = call.sharePaused;
    final tint = paused ? colors.warning : colors.success;
    return Semantics(
      liveRegion: true,
      child: Material(
        color: colors.tint(tint),
        borderRadius: BorderRadius.circular(AppRadius.md),
        child: Row(
          children: [
            Expanded(
              child: InkWell(
                onTap: call.changingVideo ? null : manage,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.md,
                  ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: AppSpacing.touchTarget,
                    ),
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        '${paused ? loc.ntRoomPaused : loc.directSharing} · ${roomShareQuality(loc, call.shareQuality)}',
                        style: colors.typography.bodyStrong.copyWith(
                          color: tint,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            AppIconButton(
              tooltip: paused ? loc.ntRoomResume : loc.ntRoomPause,
              icon: paused ? AppIcons.play : AppIcons.pause,
              onPressed: call.changingVideo
                  ? null
                  : () async {
                      if (call.sharing &&
                          !await call.pauseShare() &&
                          context.mounted &&
                          call.ready) {
                        AppNotification.error(loc.directVideoError);
                      }
                    },
            ),
            AppIconButton(
              tooltip: loc.grStopPresent,
              icon: AppIcons.cancel01,
              color: colors.danger,
              onPressed: call.changingVideo
                  ? null
                  : () async {
                      if (call.sharing &&
                          !await call.share() &&
                          context.mounted &&
                          call.ready) {
                        AppNotification.error(loc.directVideoError);
                      }
                    },
            ),
          ],
        ),
      ),
    );
  }
}
