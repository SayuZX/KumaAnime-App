import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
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
  const RoomParticipants(this.call, {super.key});
  final RoomCall call;

  Future<void> _command(
    BuildContext context,
    RoomCommand command, {
    bool? enable,
    int? target,
    RoomReaction? reaction,
  }) async {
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
            if (call.canMirror)
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: Text(loc.directMirror),
                value: call.mirror,
                onChanged: enabled ? (_) => call.toggleMirror() : null,
              ),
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
    final mic = member?.mic ?? call.mic;
    final focused = feed != null && call.spotlight == feed;
    final details = [
      if (presence.role == RoomRole.host) loc.grHost,
      if (presence.role == RoomRole.coHost) loc.grCoHost,
      if (presence.hand) loc.grHandRaised,
      if (presence.restricted) loc.grMicRestricted else if (!mic) loc.grMuted,
      if (member?.speaking == true) loc.grSpeaking,
      if (presence.reaction case final reaction?)
        roomReaction(reaction, loc).$2,
    ];
    final options = <(RoomCommand, bool, String)>[
      if (call.moderator && feed != null) ...[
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
      ],
    ];
    return ListTile(
      key: ValueKey(feed),
      contentPadding: EdgeInsets.zero,
      leading: AppIcon(mic ? AppIcons.mic01 : AppIcons.micOff01),
      title: Text(name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: details.isEmpty ? null : Text(details.join(' · ')),
      trailing: options.isEmpty
          ? null
          : PopupMenuButton<(RoomCommand, bool, String)>(
              enabled: enabled,
              tooltip: loc.navMore,
              icon: const AppIcon(AppIcons.moreHorizontal),
              itemBuilder: (_) => [
                for (final option in options)
                  PopupMenuItem(value: option, child: Text(option.$3)),
              ],
              onSelected: (action) =>
                  _command(context, action.$1, enable: action.$2, target: feed),
            ),
    );
  }
}

enum RoomMenuAction { chat, close }
