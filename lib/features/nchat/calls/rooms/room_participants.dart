import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/cosmetics/widgets/nova_nameplate.dart';
import 'package:kumaanime/features/nova_together/presentation/room_settings/room_settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'room_call.dart';
import 'room_downlink.dart';
import 'room_repository.dart';

(Object, String) roomReaction(RoomReaction reaction, AppLocalizations loc) =>
    switch (reaction) {
      RoomReaction.like => (AppIcons.thumbsUp, loc.spReact),
      RoomReaction.love => (AppIcons.favourite, loc.chHistoryFavorite),
      RoomReaction.applause => (AppIcons.star, loc.grApplause),
    };

class RoomParticipants extends StatelessWidget {
  const RoomParticipants(this.call, {super.key, required this.avatars});
  final RoomCall call;
  final Map<String, String> avatars;

  Future<void> _command(
    BuildContext context,
    RoomCommand command, {
    bool? enable,
    int? target,
    RoomReaction? reaction,
  }) async {
    if (command == RoomCommand.kick || command == RoomCommand.transfer) {
      final member = call.members.where((m) => m.feed == target).firstOrNull;
      if (member == null) return;
      final loc = AppLocalizations.of(context);
      final kick = command == RoomCommand.kick;
      final label = kick ? loc.ntRoomKick : loc.ntRoomTransfer;
      final confirmed = await AppDialog.confirm(
        context,
        title: '$label · ${member.name}',
        body: kick ? loc.ntRoomKickConfirm : loc.ntRoomTransferConfirm,
        confirmLabel: label,
        cancelLabel: loc.ncCancel,
        danger: true,
      );
      if (!confirmed ||
          !context.mounted ||
          !call.ready ||
          !call.members.any((m) => m.feed == target && m.uid == member.uid))
        return;
    }
    final ok = await call.control(
      command,
      enable: enable,
      target: target,
      reaction: reaction,
    );
    if (!ok && context.mounted && call.ready) {
      AppNotification.error(AppLocalizations.of(context).ncActionFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return ListenableBuilder(
      listenable: call,
      builder: (context, _) {
        final enabled = call.ready && !call.controlling;
        final controls = call.supportsControls;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (controls) ...[
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  AppButton.subtle(
                    label: call.presence.hand
                        ? loc.grLowerHand
                        : loc.grRaiseHand,
                    onPressed: enabled
                        ? () => _command(
                            context,
                            RoomCommand.hand,
                            enable: !call.presence.hand,
                          )
                        : null,
                  ),
                  for (final reaction in RoomReaction.values)
                    AppIconButton(
                      icon: roomReaction(reaction, loc).$1,
                      tooltip: roomReaction(reaction, loc).$2,
                      onPressed: enabled
                          ? () => _command(
                              context,
                              RoomCommand.reaction,
                              reaction: reaction,
                            )
                          : null,
                    ),
                ],
              ),
              if (call.host)
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: Text(loc.grStage),
                  subtitle: Text(loc.grStageHint),
                  value: call.stage,
                  onChanged: enabled
                      ? (on) => _command(context, RoomCommand.stage, enable: on)
                      : null,
                )
              else if (call.stage)
                Text(loc.grStageHint),
            ],
            AppButton.text(
              label: loc.msgForwardOpenChat,
              icon: AppIcons.bubbleChat,
              onPressed: call.ready
                  ? () => Navigator.pop(context, RoomMenuAction.chat)
                  : null,
            ),
            _participant(context, loc, null, enabled),
            for (final member in call.members)
              _participant(context, loc, member, enabled),
            if (call.room.canClose)
              AppButton.subtleDanger(
                label: loc.grClose,
                icon: AppIcons.callEnd01,
                onPressed: enabled
                    ? () => Navigator.pop(context, RoomMenuAction.close)
                    : null,
              ),
          ],
        );
      },
    );
  }

  Widget _participant(
    BuildContext context,
    AppLocalizations loc,
    RoomMember? member,
    bool enabled,
  ) {
    final presence = member?.presence ?? call.presence;
    final feed = member?.feed ?? call.signal.feed;
    final name = member?.name ?? loc.grMe;
    final uid = member?.uid ?? call.signal.repository.owner;
    final mic = member?.mic ?? call.mic;
    final focused = feed != null && call.spotlight == feed;
    final details = [
      if (presence.role == RoomRole.host) loc.grHost,
      if (presence.role == RoomRole.coHost) loc.grCoHost,
      if (presence.hand) loc.grHandRaised,
      if (presence.restricted) loc.grMicRestricted else if (!mic) loc.grMuted,
      if (member?.speaking ?? call.speaking) loc.grSpeaking,
      if (member?.deafened ?? call.deafened) loc.ntRoomDeafened,
      if (member?.sharing ?? call.sharing)
        (member?.sharePaused ?? call.sharePaused)
            ? loc.ntRoomPaused
            : loc.grSharing,
      if (focused) loc.grSpotlight,
      if (presence.reaction case final reaction?)
        roomReaction(reaction, loc).$2,
    ];
    final options = <(RoomCommand, bool, String)>[
      if (call.supportsControls && call.moderator && feed != null) ...[
        (
          RoomCommand.spotlight,
          !focused,
          focused ? loc.grStopSpotlight : loc.grSpotlight,
        ),
        if (member != null && presence.role == RoomRole.member)
          (
            RoomCommand.mute,
            !presence.restricted,
            presence.restricted ? loc.grAllowMic : loc.ncCallMute,
          ),
        if (call.host && member != null && presence.role != RoomRole.host)
          (
            RoomCommand.coHost,
            presence.role != RoomRole.coHost,
            presence.role == RoomRole.coHost
                ? loc.grRemoveCoHost
                : loc.grMakeCoHost,
          ),
        if (call.room.together &&
            member != null &&
            presence.role != RoomRole.host) ...[
          if (call.host) (RoomCommand.transfer, true, loc.ntRoomTransfer),
          if (call.host || presence.role == RoomRole.member)
            (RoomCommand.kick, true, loc.ntRoomKick),
        ],
      ],
    ];
    return Column(
      key: ValueKey((uid, feed)),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          contentPadding: EdgeInsets.zero,
          leading: FluentAvatar(
            avatar: avatars[uid] ?? '',
            name: name,
            userId: uid,
            inChat: true,
            size: 40,
            ring: (member?.speaking ?? call.speaking)
                ? context.appColors.success
                : null,
          ),
          title: NovaNameplate(
            uid: uid,
            inChat: true,
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                if (call.room.together) ...[
                  const SizedBox(width: AppSpacing.xs),
                  Semantics(
                    label: loc.ahPremium,
                    child: AppIcon(
                      AppIcons.crown,
                      size: AppIconSize.sm,
                      color: context.appColors.warning,
                    ),
                  ),
                ],
              ],
            ),
          ),
          subtitle: details.isEmpty ? null : Text(details.join(' · ')),
          trailing: options.isEmpty
              ? AppIcon(mic ? AppIcons.mic01 : AppIcons.micOff01)
              : PopupMenuButton<(RoomCommand, bool, String)>(
                  enabled: enabled,
                  tooltip: loc.navMore,
                  icon: const AppIcon(AppIcons.moreHorizontal),
                  itemBuilder: (_) => [
                    for (final option in options)
                      PopupMenuItem(value: option, child: Text(option.$3)),
                  ],
                  onSelected: (action) => _command(
                    context,
                    action.$1,
                    enable: action.$2,
                    target: feed,
                  ),
                ),
        ),
        if (member != null)
          RoomGainControl(
            label: loc.ntRoomVolume,
            value: call.volume(member.feed),
            apply: call.ready
                ? (value) => call.setVolume(member.feed, value)
                : null,
          ),
      ],
    );
  }
}

enum RoomMenuAction { chat, close }
