import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class RoomControls extends StatelessWidget {
  const RoomControls({
    super.key,
    required this.call,
    required this.camera,
    required this.chat,
    required this.participants,
    required this.settings,
    required this.watch,
    required this.share,
  });

  final RoomCall call;
  final VoidCallback camera, chat, participants, settings, watch, share;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final loc = AppLocalizations.of(context);
    final leave = CallAction(
      loc.grLeave,
      AppIcons.callEnd01,
      call.lease.leave,
      fill: colors.danger,
      loading: call.phase == CallPhase.ending,
    );
    if (!call.ready) return leave;
    return LayoutBuilder(
      builder: (context, box) {
        final compact = box.maxWidth < 336;
        final together = call.room.together;
        final watchLabel = together && call.together.available
            ? loc.ntRoomWatchLive
            : loc.ntRoomWatch;
        final wide = box.maxWidth >= 560;
        final mic = RoomMicrophone(
          enabled: !call.presence.restricted && !call.deafened,
          muted: !call.mic,
          talking: call.talking,
          deafened: call.deafened,
          toggle: call.toggleMic,
          hold: call.pushToTalk,
        );
        final buttons = [
          mic,
          if (call.room.mediaVideo && !call.sharing)
            CallAction(
              call.camera ? loc.grStopVideo : loc.grStartVideo,
              call.camera ? AppIcons.video01 : AppIcons.videoOff,
              camera,
              loading: call.changingVideo,
              selected: call.camera,
            ),
          if (!compact || !together)
            CallAction(loc.ntRoomChat, AppIcons.bubbleChat, chat),
          if (wide)
            CallAction(loc.grParticipants, AppIcons.userMultiple, participants),
          if (together && wide && !call.sharing)
            CallAction(
              loc.grPresent,
              AppIcons.tv01,
              share,
              loading: call.changingVideo,
            ),
          if (together && !wide)
            CallAction(
              watchLabel,
              AppIcons.film01,
              watch,
              selected: call.together.available,
            ),
          CallAction(loc.ntRoomSettings, AppIcons.moreHorizontal, settings),
          leave,
        ];
        return Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          runSpacing: AppSpacing.sm,
          children: [
            ...buttons,
            if (together && wide)
              SizedBox(
                width:
                    (box.maxWidth -
                            buttons.length *
                                (AppSpacing.touchTarget + AppSpacing.sm))
                        .clamp(128.0, 232.0),
                child: AppButton.primary(
                  label: watchLabel,
                  icon: AppIcons.film01,
                  onPressed: watch,
                ),
              ),
          ],
        );
      },
    );
  }
}

class RoomMicrophone extends StatelessWidget {
  const RoomMicrophone({
    super.key,
    required this.enabled,
    required this.muted,
    required this.talking,
    required this.deafened,
    required this.toggle,
    required this.hold,
  });

  final bool enabled, muted, talking, deafened;
  final VoidCallback toggle;
  final ValueChanged<bool> hold;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final color = !enabled
        ? colors.interactive
        : talking
        ? colors.success
        : muted
        ? colors.text
        : colors.layerAlt;
    final label = deafened
        ? loc.ntRoomDeafened
        : !enabled
        ? loc.grMicRestricted
        : talking
        ? loc.ntRoomTalking
        : muted
        ? loc.grUnmute
        : loc.ncCallMute;
    final canHold = enabled && (muted || talking);
    return Semantics(
      label: label,
      hint: canHold && !talking ? loc.ntRoomHold : null,
      button: true,
      enabled: enabled,
      child: Tooltip(
        triggerMode: TooltipTriggerMode.manual,
        message: canHold && !talking ? '$label · ${loc.ntRoomHold}' : label,
        excludeFromSemantics: true,
        child: GestureDetector(
          onLongPressStart: canHold ? (_) => hold(true) : null,
          onLongPressEnd: canHold ? (_) => hold(false) : null,
          onLongPressCancel: canHold ? () => hold(false) : null,
          child: Material(
            color: color,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: enabled && !talking ? toggle : null,
              child: SizedBox.square(
                dimension: AppSpacing.touchTarget,
                child: Center(
                  child: AppIcon(
                    muted ? AppIcons.micOff01 : AppIcons.mic01,
                    color: enabled
                        ? AppColors.foreground(color)
                        : colors.textSub,
                    size: AppIconSize.lg,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
