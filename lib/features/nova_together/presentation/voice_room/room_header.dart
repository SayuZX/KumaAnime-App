import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_call.dart';
import 'package:kumaanime/features/nchat/calls/session/call_quality.dart';
import 'package:kumaanime/features/nchat/calls/widgets/call_controls.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

class RoomHeader extends StatelessWidget {
  const RoomHeader({
    super.key,
    required this.call,
    required this.minimize,
    required this.invite,
    required this.participants,
    required this.speaker,
    required this.toggleLayout,
    required this.pip,
  });
  final RoomCall call;
  final VoidCallback minimize, invite, participants, toggleLayout;
  final VoidCallback? pip;
  final bool speaker;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final colors = context.appColors;
    final room = call.room;
    final count = call.members.length + 1;
    final (quality, color, bars) = switch (call.quality) {
      CallQuality.good => (loc.directQualityGood, colors.success, 3),
      CallQuality.fair => (loc.directQualityFair, colors.warning, 2),
      CallQuality.poor => (loc.directQualityPoor, colors.danger, 1),
      _ => ('', colors.textSub, 0),
    };
    return LayoutBuilder(
      builder: (context, box) => Row(
        children: [
          AppIconButton(
            icon: call.ready ? AppIcons.arrowDown01 : AppIcons.cancel01,
            tooltip: call.ready ? loc.grMinimize : loc.ncCancel,
            onPressed: call.ready ? minimize : call.lease.leave,
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      if (room.private) ...[
                        Semantics(
                          label: loc.ntRoomPrivate,
                          child: AppIcon(
                            AppIcons.lock,
                            size: AppIconSize.sm,
                            color: colors.textSub,
                          ),
                        ),
                        const SizedBox(width: AppSpacing.xs),
                      ],
                      Flexible(
                        child: Text(
                          room.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: colors.typography.subtitle,
                        ),
                      ),
                    ],
                  ),
                  DefaultTextStyle(
                    style: colors.typography.caption,
                    child: Row(
                      children: [
                        if (call.ready && bars > 0) ...[
                          Tooltip(
                            message: quality,
                            triggerMode: TooltipTriggerMode.tap,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                for (var i = 0; i < 3; i++)
                                  Container(
                                    width: 3,
                                    height: 5 + 3.0 * i,
                                    margin: const EdgeInsets.only(right: 2),
                                    color: i < bars
                                        ? color
                                        : colors.strokeStrong,
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                        ],
                        Flexible(child: CallStatusText(call.lease)),
                        if (call.ready &&
                            box.maxWidth >= 560 &&
                            quality.isNotEmpty)
                          Flexible(
                            child: Text(
                              ' · $quality',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        if (call.deafened || call.talking) ...[
                          const SizedBox(width: AppSpacing.xs),
                          Semantics(
                            liveRegion: true,
                            label: call.deafened
                                ? loc.ntRoomDeafened
                                : loc.ntRoomTalking,
                            child: AppIcon(
                              call.deafened
                                  ? AppIcons.volumeOff
                                  : AppIcons.audioWave01,
                              color: call.deafened
                                  ? colors.warning
                                  : colors.success,
                              size: AppIconSize.sm,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (call.ready) ...[
            if (pip != null && box.maxWidth >= 600)
              AppIconButton(
                icon: AppIcons.minimize01,
                tooltip: loc.grPip,
                onPressed: pip,
              ),
            if (box.maxWidth >= 390)
              AppIconButton(
                icon: AppIcons.userAdd01,
                tooltip: loc.grInvite,
                onPressed: invite,
              ),
            if (count > 1)
              AppIconButton(
                icon: speaker ? AppIcons.grid : AppIcons.audioWave01,
                tooltip: speaker ? loc.ntRoomGrid : loc.ntRoomSpeaker,
                onPressed: toggleLayout,
              ),
            Tooltip(
              message: '${loc.grParticipants} · ${loc.grCount(count)}',
              child: TextButton.icon(
                onPressed: participants,
                icon: const AppIcon(
                  AppIcons.userMultiple,
                  size: AppIconSize.md,
                ),
                label: Text('$count'),
                style: TextButton.styleFrom(
                  minimumSize: const Size.square(AppSpacing.touchTarget),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                  ),
                  foregroundColor: colors.text,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
