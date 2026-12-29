import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/callModels.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/monetization/verifiedClaimService.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/calls/session/call_session_manager.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfilePage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart'
    show openAppSettings;

import '../history/call_record.dart';

bool callablePeer(String owner, String peer) =>
    SocialService.validProfileUid(peer) &&
    peer != owner &&
    peer != VerifiedClaimService.botUid &&
    !ChatService.instance.blocked.contains(peer);

final class CallActions extends ValueNotifier<String?> {
  CallActions(this.owner) : super(null);

  final String owner;
  final _chat = ChatService.instance;
  bool _closed = false;

  bool _valid(BuildContext context) =>
      !_closed && context.mounted && owner == _chat.uid;

  void profile(BuildContext context, Map<String, String> card) {
    final peer = card['uid'] ?? '';
    if (!_valid(context) || !callablePeer(owner, peer)) return;
    NChatRoutes.push(
      context,
      AndroidUserProfilePage(peerUid: peer, peerInfo: card),
    );
  }

  void room(BuildContext context, CallRecord row) {
    if (!_valid(context)) return;
    CallRooms.open(
      context,
      conversationId: row.conversationId,
      roomId: row.roomId,
    );
  }

  Future<void> message(
    BuildContext context,
    CallRecord row,
    Map<String, String> card,
  ) async {
    if (!_valid(context) || value != null) return;
    final loc = AppLocalizations.of(context);
    value = row.key;
    try {
      if (row.group) {
        final room = await _chat.getConversation(row.conversationId);
        if (!_valid(context)) return;
        if (room == null || !room.participants.contains(owner)) {
          AppNotification.error(loc.msgStartChatFailed);
          return;
        }
        NChatRoutes.push(
          context,
          AndroidChatRoomPage(
            conversationId: room.id,
            peerInfo: {'nickname': room.name, 'avatar': room.avatar},
            kind: nchatKindFrom(room.kind),
          ),
        );
        return;
      }
      if (!callablePeer(owner, row.peer)) {
        AppNotification.warning(loc.msgStartChatFailed);
        return;
      }
      final id = row.conversationId.isNotEmpty
          ? row.conversationId
          : (await _chat.openConversationWith(row.peer)).id;
      if (!_valid(context)) return;
      NChatRoutes.push(
        context,
        AndroidChatRoomPage(conversationId: id, peerInfo: card),
      );
    } on ChatAccessDenied {
      if (_valid(context)) AppNotification.warning(loc.msgStartChatFailed);
    } on FirebaseException {
      if (_valid(context)) AppNotification.error(loc.msgStartChatFailed);
    } finally {
      if (!_closed) value = null;
    }
  }

  Future<void> start(
    BuildContext context,
    Map<String, String> card,
    CallType type, {
    String conversationId = '',
  }) async {
    if (!_valid(context) || value != null) return;
    final loc = AppLocalizations.of(context);
    final peer = card['uid'] ?? '';
    if (!callablePeer(owner, peer)) {
      AppNotification.warning(loc.ncCallUnavailable);
      return;
    }
    if (CallSessionManager.instance.busy) {
      AppNotification.warning(loc.ncCallBusy);
      return;
    }
    value = peer;
    try {
      final chatId = conversationId.isNotEmpty
          ? conversationId
          : (await _chat.openConversationWith(peer)).id;
      if (!_valid(context) || ModalRoute.of(context)?.isCurrent == false)
        return;
      final result = await CallService.instance.startCall(
        chatId: chatId,
        peerUid: peer,
        peerInfo: card,
        type: type,
      );
      if (!_valid(context)) return;
      switch (result) {
        case CallStartResult.started:
          return;
        case CallStartResult.permissionDenied:
          AppNotification.warning(
            type == CallType.video
                ? loc.ncCallCamPermission
                : loc.ncCallMicPermission,
            actionLabel: loc.ncCallOpenSettings,
            onAction: openAppSettings,
          );
        case CallStartResult.busy:
          AppNotification.warning(loc.ncCallBusy);
        case CallStartResult.offline:
        case CallStartResult.blocked:
        case CallStartResult.failed:
          AppNotification.error(loc.ncCallUnavailable);
      }
    } on ChatAccessDenied {
      if (_valid(context)) AppNotification.warning(loc.ncCallUnavailable);
    } on FirebaseException {
      if (_valid(context)) AppNotification.error(loc.ncCallUnavailable);
    } finally {
      if (!_closed) value = null;
    }
  }

  @override
  void dispose() {
    _closed = true;
    super.dispose();
  }
}
