import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/invitations/invite_inbox.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/androidCatalogSharePage.dart';

Future<void> openChatInvite(BuildContext context, Conversation room) async {
  final chat = ChatService.instance;
  final owner = chat.uid;
  if (owner == null) return;
  final loc = AppLocalizations.of(context);
  if (!room.participants.contains(owner)) {
    if (room.isClanChat ||
        (room.visibility != 'public' && room.inviteToken.isEmpty)) {
      AppNotification.warning(loc.ncInviteInvalid);
      return;
    }
    final joined = await AppBottomSheet.show<bool>(
      context,
      child: InvitationPreview(uid: owner, room: room),
    );
    if (joined != true) return;
  }
  if (!context.mounted || owner != chat.uid) return;
  await NChatRoutes.push<void>(
    context,
    AndroidChatRoomPage(
      conversationId: room.id,
      peerInfo: nchatGroupPeer(room),
      kind: nchatKindFrom(room.kind),
    ),
  );
}

Future<Conversation?> chooseChatDiscussion(BuildContext context) async {
  final chat = ChatService.instance;
  final owner = chat.uid;
  final loc = AppLocalizations.of(context);
  final title = await AndroidCatalogSharePage.open(context, discussion: true);
  if (title == null || !context.mounted || owner == null || chat.uid != owner)
    return null;
  final confirmed = await AppDialog.confirm(
    context,
    title: title.title,
    body: loc.ncDiscussionPrompt,
    confirmLabel: loc.ncJoin,
    cancelLabel: loc.ncCancel,
  );
  if (!confirmed || !context.mounted || chat.uid != owner) return null;
  try {
    final room = await chat.openDiscussion(title);
    return chat.uid == owner ? room : null;
  } catch (error) {
    Logs.messages.log('Discussion unavailable: ${error.runtimeType}');
    if (context.mounted) AppNotification.error(loc.msgStartChatFailed);
    return null;
  }
}
