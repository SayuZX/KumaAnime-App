import 'dart:io';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

enum RoomSetting {
  output,
  share,
  wallpaper,
  participants,
  chat,
  invite,
  pip,
  watch,
}

Map<String, String> roomWallpapers(AppLocalizations loc) => {
  'default': loc.ntRoomDefault,
  'aurora': loc.ntRoomAurora,
  'sunset': loc.ntRoomSunset,
  'ocean': loc.ntRoomOcean,
};

Decoration roomWallpaper(String wallpaper) {
  final colors = AppColors.dark;
  final tone = switch (wallpaper) {
    'aurora' => colors.iris,
    'sunset' => colors.peach,
    'ocean' => colors.sky,
    _ => colors.accent,
  };
  return BoxDecoration(
    gradient: LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [
        Color.alphaBlend(
          tone.withValues(alpha: wallpaper == 'default' ? .07 : .32),
          colors.background,
        ),
        colors.background,
        Color.alphaBlend(
          tone.withValues(alpha: wallpaper == 'default' ? .03 : .14),
          colors.background,
        ),
      ],
    ),
  );
}

class RoomSettings extends StatelessWidget {
  const RoomSettings(
    this.call, {
    super.key,
    required this.pip,
    required this.wallpaper,
  });
  final RoomCall call;
  final bool pip;
  final String wallpaper;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    Future<void> apply(Future<bool> Function() operation) async {
      if (!await operation() && context.mounted && call.ready) {
        AppNotification.error(loc.ncActionFailed);
      }
    }

    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final ready = call.ready;
        final video = ready && !call.changingVideo;
        Widget option(
          Object icon,
          String title,
          VoidCallback? onTap, {
          String? subtitle,
        }) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: AppIcon(icon),
          enabled: ready && onTap != null,
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          onTap: ready ? onTap : null,
        );
        VoidCallback choose(RoomSetting option) =>
            () => Navigator.pop(context, option);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (call.room.together) ...[
              option(
                AppIcons.film01,
                call.together.available ? loc.ntRoomWatchLive : loc.ntRoomWatch,
                choose(RoomSetting.watch),
              ),
              option(
                AppIcons.tv01,
                call.sharing ? loc.grSharing : loc.grPresent,
                video ? choose(RoomSetting.share) : null,
                subtitle: !call.sharing && !call.canShare
                    ? loc.ntRoomUnavailable
                    : null,
              ),
            ],
            option(
              AppIcons.userMultiple,
              loc.grParticipants,
              choose(RoomSetting.participants),
              subtitle: loc.grCount(call.members.length + 1),
            ),
            option(
              AppIcons.bubbleChat,
              loc.ntRoomChat,
              choose(RoomSetting.chat),
            ),
            option(
              AppIcons.userAdd01,
              loc.grInvite,
              choose(RoomSetting.invite),
            ),
            if (call.supportsControls)
              option(
                AppIcons.arrowUp01,
                call.presence.hand ? loc.grLowerHand : loc.grRaiseHand,
                call.controlling
                    ? null
                    : () => apply(
                        () => call.control(
                          RoomCommand.hand,
                          enable: !call.presence.hand,
                        ),
                      ),
              ),
            const Divider(),
            option(
              switch (call.output) {
                'bluetooth' => AppIcons.bluetooth,
                'wired-headset' => AppIcons.headphones,
                'speaker' => AppIcons.volumeHigh,
                _ => AppIcons.volumeLow,
              },
              loc.grAudio,
              choose(RoomSetting.output),
              subtitle: call.presence.restricted
                  ? loc.grMicRestricted
                  : loc.grHoldToTalk,
            ),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              secondary: AppIcon(
                call.deafened ? AppIcons.volumeOff : AppIcons.volumeHigh,
              ),
              title: Text(call.deafened ? loc.ntRoomListen : loc.ntRoomDeafen),
              value: call.deafened,
              onChanged: ready ? (_) => call.toggleDeafen() : null,
            ),
            if (call.canSetSensitivity)
              RoomGainControl(
                label: loc.ntRoomSensitivity,
                value: call.sensitivity,
                apply: ready ? call.setSensitivity : null,
              ),
            if (call.canIsolateVoice)
              if (Platform.isIOS)
                option(
                  AppIcons.audioWave01,
                  loc.ntRoomIsolation,
                  () => apply(call.toggleVoiceIsolation),
                  subtitle: loc.ntRoomEffects,
                )
              else
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  secondary: const AppIcon(AppIcons.audioWave01),
                  title: Text(loc.ntRoomIsolation),
                  value: call.voiceIsolation,
                  onChanged: ready
                      ? (_) => apply(call.toggleVoiceIsolation)
                      : null,
                ),
            if (call.camera) ...[
              option(
                AppIcons.cameraRotated01,
                loc.ncCallFlipCamera,
                video ? () => apply(call.switchCamera) : null,
              ),
              if (call.canMirror)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(loc.directMirror),
                  value: call.mirror,
                  onChanged: video ? (_) => call.toggleMirror() : null,
                ),
              if (call.canBlur)
                option(
                  AppIcons.sparkles,
                  loc.ntRoomBlur,
                  video ? () => apply(call.toggleBlur) : null,
                  subtitle: loc.ntRoomEffects,
                ),
            ],
            if (pip)
              option(AppIcons.minimize01, loc.grPip, choose(RoomSetting.pip)),
            if (call.room.together)
              option(
                AppIcons.image01,
                loc.ntRoomWallpaper,
                choose(RoomSetting.wallpaper),
                subtitle: roomWallpapers(loc)[wallpaper],
              ),
            Text(loc.ntRoomHint, style: context.appColors.typography.bodySub),
          ],
        );
      },
    );
  }
}

/// Commit one native gain update at release rather than enqueueing one per pixel.
class RoomGainControl extends StatefulWidget {
  const RoomGainControl({
    super.key,
    required this.label,
    required this.value,
    required this.apply,
  });
  final String label;
  final double value;
  final Future<void> Function(double)? apply;

  @override
  State<RoomGainControl> createState() => _RoomGainControlState();
}

class _RoomGainControlState extends State<RoomGainControl> {
  double? _draft;
  bool _pending = false;

  Future<void> _save(double value) async {
    final apply = widget.apply;
    if (apply == null || _pending) return;
    setState(() => _pending = true);
    try {
      await apply(value);
    } on Exception {
      if (mounted)
        AppNotification.warning(AppLocalizations.of(context).ncActionFailed);
    } finally {
      if (mounted)
        setState(() {
          _pending = false;
          _draft = null;
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final gain = _draft ?? widget.value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${widget.label} · ${(gain * 100).round()}%'),
        Semantics(
          label: widget.label,
          child: Slider(
            value: gain,
            divisions: 20,
            onChanged: widget.apply == null || _pending
                ? null
                : (value) => setState(() => _draft = value),
            onChangeEnd: _save,
          ),
        ),
      ],
    );
  }
}
