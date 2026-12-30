import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/features/content/browse/browse.dart'
    show NovaContentDetailPage;
import 'package:kumaanime/features/content/downloads/downloads.dart'
    show NovaDownloadsPage;
import 'package:kumaanime/core/notifications/notification_actions.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/features/nchat/settings/security/devices_page.dart';
import 'package:kumaanime/ui/android/pages/account/androidFriendsPage.dart';
import 'package:kumaanime/ui/android/pages/account/androidRankAchievementsPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidClanInvitePage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatAccountPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidPaymentHistoryPage.dart';
import 'package:kumaanime/ui/android/pages/messages/androidNChatQuestsPage.dart';
import 'package:kumaanime/ui/android/pages/monetization/androidSubscriptionPage.dart';

import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/notifications/native_notifications.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/messages/callService.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageNotifier.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/features/nchat/nchat.dart'
    show InviteInbox, SpaceBoardPage;
import 'package:kumaanime/features/requests/requests.dart'
    show AnimeRequestService, AndroidRequestDetailPage, RequestNotifier;
import 'package:kumaanime/ui/android/pages/messages/androidChatRoomPage.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTiles.dart';
import 'package:material_ui/material_ui.dart';

class NotificationRouter {
  const NotificationRouter(this.navigator);
  final GlobalKey<NavigatorState> navigator;

  void start() {
    MessageNotifier.instance.start();
    RequestNotifier.instance.start(navigator, _request);
  }

  /// False leaves a transiently unavailable destination in the push retry queue.
  Future<bool> open(Map<String, String> data) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return false;
    if (data['recipientUid'] != uid) return true;
    final kind = data['kind'];
    if (kind == 'call_cancel') return _cancelCall(data);
    if (kind == 'call') return _call(data);
    final context = navigator.currentContext;
    if (context == null) return false;
    if (kind == 'roomReminder') {
      final roomId = data['roomId'];
      if (validNotificationId(roomId))
        unawaited(CallRooms.open(context, roomId: roomId));
      return true;
    }
    final page = switch (kind) {
      'security' => const NChatDevicesPage(),
      'standing' => const AndroidNChatAccountPage(standing: true),
      'subscription' when data['status'] == 'active' => const AndroidPaymentHistoryPage(),
      'contentDownload' => const NovaDownloadsPage(),
      'contentRelease' when data['contentId']?.contains(':') == true =>
        NovaContentDetailPage(id: data['contentId']!),
      'friend' => const AndroidFriendsPage(showRequests: true),
      'clanInvite' when validNotificationId(data['token']) =>
        AndroidClanInvitePage(token: data['token']!),
      'quest' => const AndroidNChatQuestsPage(),
      'achievement' => const AndroidRankAchievementsPage(),
      'subscription' => const AndroidSubscriptionPage(),
      _ => null,
    };
    if (page != null) {
      unawaited(NChatRoutes.push<void>(context, page));
      return true;
    }
    return switch (kind) {
      'request' => await _request(data['requestId'] ?? ''),
      'spaceInvite' ||
      'spaceBoard' ||
      'announcement' ||
      'event' => await _space(data),
      'message' ||
      'mention' ||
      'reply' ||
      'reaction' ||
      'callReminder' ||
      'missedCall' => await _message(data),
      _ => true,
    };
  }

  Future<bool> _cancelCall(Map<String, String> data) async {
    await CallService.instance.handleRemoteMessage(data);
    return true;
  }

  Future<bool> _call(Map<String, String> data) async {
    if (!validNotificationId(data['callId'])) return true;
    final operation = data['action'] == 'accept' ? 'accept' : 'open';
    final action = <String, String?>{...data, 'action': operation};
    final service = CallService.instance;
    if (!service.available || service.onPresent == null) {
      CallService.pendingNotificationAction = action;
      return true;
    }
    CallService.pendingNotificationAction = null;
    await service.handleNotificationAction(operation, action);
    return true;
  }

  Future<bool> _request(String id) async {
    if (id.isEmpty || id.contains('/')) return true;
    final state = navigator.currentState;
    final service = AnimeRequestService.instance;
    final owner = service.uid;
    if (state == null || owner == null) return false;
    try {
      final request = await service
          .watchRequest(id)
          .first
          .timeout(const Duration(seconds: 8));
      if (request == null) return false;
      if (!state.mounted ||
          owner != service.uid ||
          request.requesterId != owner)
        return true;
      unawaited(
        state.push<void>(
          MaterialPageRoute(
            builder: (_) => AndroidRequestDetailPage(request: request),
          ),
        ),
      );
      return true;
    } on Exception catch (error) {
      Logs.app.log('[REQUESTS] Notification open failed: ${error.runtimeType}');
      return false;
    }
  }

  Future<Conversation?> _destination(String id, String uid) async {
    final snapshot = await NovaStore.instance
        .collection('chats')
        .doc(id)
        .get(serverOnly: true);
    final data = snapshot.data();
    if (data == null) return null;
    final room = Conversation.fromMap(data, id);
    if (!room.participants.contains(uid) ||
        room.isHiddenFor(uid) ||
        (room.kind == 'direct' &&
            ChatService.instance.blocked.contains(room.otherParticipant(uid))))
      return null;
    return room;
  }

  bool _unavailable(String uid, {bool message = false}) {
    if (FirebaseAuth.instance.currentUser?.uid == uid) {
      final loc = noticeStrings();
      AppNotification.warning(message ? loc.ncmMissing : loc.roomUnavailable);
    }
    return true;
  }

  bool _readError(String uid, String code) =>
      const {'not-found', 'permission-denied'}.contains(code) &&
      _unavailable(uid);

  Future<bool> _space(Map<String, String> data) async {
    final context = navigator.currentContext;
    final chat = ChatService.instance;
    final uid = chat.uid;
    if (context == null || uid == null) return false;
    if (data['recipientUid'] != uid) return true;
    if (data['kind'] == 'spaceInvite') {
      unawaited(NChatRoutes.push<void>(context, InviteInbox(uid: uid)));
      return true;
    }
    final id = data['conversationId'] ?? '';
    if (!validNotificationId(id)) return _unavailable(uid);
    try {
      final room = await _destination(id, uid);
      if (room == null) return _unavailable(uid);
      if (!context.mounted || chat.uid != uid) return false;
      unawaited(NChatRoutes.push<void>(context, SpaceBoardPage(room: room)));
      return true;
    } on FirebaseException catch (error) {
      return _readError(uid, error.code);
    }
  }

  Future<bool> _message(Map<String, String> data) async {
    final id = data['conversationId'] ?? data['chatId'] ?? '';
    final owner = data['recipientUid']!;
    if (!validNotificationId(id)) return _unavailable(owner);
    final context = navigator.currentContext;
    if (context == null) return false;
    if (data['conversationKind'] == 'support' || id.startsWith('support_')) {
      return _support(context, id, owner);
    }
    final chat = ChatService.instance;
    if (chat.uid != owner) return false;
    final messageId = data['messageId'];
    late final Conversation conversation;
    try {
      final room = await _destination(id, owner);
      if (room == null) return _unavailable(owner);
      conversation = room;
      if (messageId != null) {
        if (!validNotificationId(messageId))
          return _unavailable(owner, message: true);
        final snapshot = await NovaStore.instance
            .collection('chats')
            .doc(id)
            .collection('messages')
            .doc(messageId)
            .get(serverOnly: true);
        final raw = snapshot.data();
        final message = raw == null
            ? null
            : ChatMessage.fromMap(raw, messageId);
        if (!notificationMessageVisible(room, owner, message))
          return _unavailable(owner, message: true);
      }
    } on FirebaseException catch (error) {
      return _readError(owner, error.code);
    }
    if (owner != chat.uid) return false;
    if (chat.activeConversationId == id) return true;
    final peer = conversation.kind == 'direct'
        ? await chat.peerInfo(conversation.otherParticipant(owner))
        : nchatGroupPeer(conversation);
    if (!context.mounted || owner != chat.uid) return false;
    unawaited(
      NChatRoutes.push<void>(
        context,
        AndroidChatRoomPage(
          conversationId: conversation.id,
          peerInfo: peer,
          kind: nchatKindFrom(conversation.kind),
          initialMessageId: messageId,
        ),
      ),
    );
    return true;
  }

  Future<bool> _support(BuildContext context, String id, String owner) async {
    final service = SupportChatService.instance;
    if (owner != service.uid) return false;
    if (service.activeConversationId == id) return true;
    try {
      final room = (await service.state(id)).conversation;
      if (!context.mounted || owner != service.uid) return false;
      unawaited(
        NChatRoutes.push<void>(
          context,
          AndroidChatRoomPage(
            conversationId: room.id,
            kind: NChatKind.support,
            peerInfo: {
              'nickname': room.name,
              'description': room.description,
              'avatar': room.avatar,
              'kind': 'support',
            },
          ),
        ),
      );
      return true;
    } on SupportChatException catch (error) {
      Logs.messages.log(
        'support notification open failed: ${error.diagnostic}',
      );
      return _readError(owner, error.code);
    }
  }
}

bool notificationMessageVisible(
  Conversation room,
  String uid,
  ChatMessage? message,
) {
  if (!room.participants.contains(uid) ||
      room.isHiddenFor(uid) ||
      message == null ||
      message.deleted ||
      message.isHiddenFor(uid))
    return false;
  final cutoff = room.clearedAt[uid];
  return cutoff == null || message.createdAt?.isAfter(cutoff) == true;
}
