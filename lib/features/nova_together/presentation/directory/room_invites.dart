import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_editor.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';
import 'package:kumaanime/features/nova_together/presentation/premium/together_offer.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'invite_picker.dart';

bool _available(BuildContext context, RoomRepository repository) =>
    context.mounted && repository.active && !DeviceProtection.instance.locked(chat: true);

Future<void> sendRoomLink(BuildContext context, RoomRepository repository, RoomInfo room) async {
  if (!_available(context, repository) || ChatService.instance.uid != repository.owner) return;
  final loc = AppLocalizations.of(context);
  final dismiss = AppNotification.loading(loc.ncSending);
  try {
    final start = room.startsAt;
    final stamp = start == null ? '' : '\n${loc.grStarts('${roomDate(context, start)} ${start.timeZoneName}')}';
    final access = room.private ? '\n${loc.ntEntryPrivateHint}' : '';
    final label = room.watchSeed == null ? '' : '${loc.ntEntryWatch} · ';
    final sent = await ChatService.instance.sendText(
      room.convId,
      '$label${room.title}$stamp$access\n${room.link}',
    );
    if (!_available(context, repository)) return;
    if (sent != null) {
      AppNotification.success(loc.grLinkSent);
    } else {
      AppNotification.error(loc.ntEntryFailed);
    }
  } on Exception {
    if (context.mounted) AppNotification.error(loc.ntEntryFailed);
  } finally {
    dismiss();
  }
}

Future<void> inviteRoomMembers(BuildContext context, RoomRepository repository, RoomInfo room) async {
  if (!_available(context, repository)) return;
  final loc = AppLocalizations.of(context);
  try {
    final directory = await repository.list(room.convId);
    if (!context.mounted || !_available(context, repository)) return;
    final current = directory.rooms.where((item) => item.id == room.id).firstOrNull;
    if (current == null || !current.host || !current.private) {
      AppNotification.warning(current == null ? loc.grClosed : loc.grNoAccess);
      return;
    }
    if (current.invitees.length >= current.limit - 1) {
      AppNotification.warning(loc.ntEntryFull);
      return;
    }
    final invitees = await pickRoomInvitees(
      context,
      repository: repository,
      conversationId: room.convId,
      capacity: current.limit - 1,
      existing: current.invitees,
      creatorId: current.creatorId,
    );
    if (invitees == null || invitees.isEmpty || !context.mounted || !_available(context, repository)) return;
    await repository.invite(room.id, invitees);
    if (!context.mounted || !_available(context, repository)) return;
    final share = await AppDialog.confirm(
      context,
      title: loc.grSendLink,
      body: loc.ntEntryAdded,
      cancelLabel: loc.ncCancel,
      confirmLabel: loc.ncSend,
    );
    if (share && context.mounted) await sendRoomLink(context, repository, current);
  } on Exception catch (error) {
    if (!context.mounted) return;
    if (requiresTogetherPremium(error)) {
      await showTogetherOffer(context);
    } else {
      AppNotification.error(roomError(loc, error));
    }
  }
}
