import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/supportChatService.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/settings/security/device_protection.dart';

bool validNotificationId(String? id) =>
    id != null &&
    id.isNotEmpty &&
    id.length <= 512 &&
    id != '.' &&
    id != '..' &&
    !id.contains('/') &&
    !id.contains('\u0000');

String notificationReplyId(
  String uid,
  String room,
  String event,
  String text,
) => sha256
    .convert(utf8.encode(jsonEncode([uid, room, event, text])))
    .toString();

bool receiptMatches(
  Map<String, dynamic> data,
  String uid,
  String? messageId,
  int? through,
) {
  final last = data['lastMessageAt'];
  return last is Timestamp &&
      (through == null || last.millisecondsSinceEpoch <= through) &&
      (messageId == null ||
          data['lastMessageId'] == null ||
          data['lastMessageId'] == messageId) &&
      (data['kind'] == 'support' ||
          (data['participants'] as List?)?.contains(uid) == true);
}

/// Silent notification actions run before SocialService or Hive is ready.
/// Use the same authenticated send endpoint and receipt transaction as the room.
Future<bool> performMessageAction(
  Map<String, String> data, {
  String? reply,
}) async {
  final room = data['conversationId'] ?? '';
  final uid = data['recipientUid'] ?? '';
  final messageId = data['messageId'];
  if (data['kind'] != 'message' ||
      data['protected'] == 'true' ||
      !validNotificationId(room) ||
      !validNotificationId(uid) ||
      !validNotificationId(messageId) ||
      !await FirebaseBootstrap.ensureInitialized())
    return false;
  final auth = FirebaseAuth.instance;
  if (await DeviceProtection.isProtected(uid) || auth.currentUser?.uid != uid)
    return false;
  final db = NovaStore.instance;
  final ref = db.collection('chats').doc(room);
  final support = room.startsWith('support_');
  String? sentId;
  if (reply != null) {
    final text = reply.trim();
    if (text.isEmpty) return false;
    final key = notificationReplyId(
      uid,
      room,
      data['updateId'] ?? messageId!,
      text,
    );
    if (support) {
      sentId = await SupportChatService.instance.sendText(
        room,
        clientMessageId: key,
        text: text,
        replyToId: messageId,
      );
    } else {
      final result = await novaMemberCall(
        'nchatMessage',
        const Duration(seconds: 10),
        {
          'owner': uid,
          'id': room,
          'action': 'send',
          'clientMessageId': key,
          'message': {'type': 'text', 'text': text, 'replyToId': messageId},
        },
      );
      sentId = result['id'] as String;
    }
  }
  if (auth.currentUser?.uid != uid) return false;
  return db.runTransaction<bool>((tx) async {
    final chat = (await tx.get(ref)).data();
    if (chat == null || auth.currentUser?.uid != uid) return false;
    // A late tap on an older notification must never clear a new inbound message.
    final ownReply =
        sentId != null &&
        chat['lastSenderId'] == uid &&
        (support || chat['lastMessageId'] == sentId);
    final through = int.tryParse(data['createdAt'] ?? '');
    if (!ownReply && !receiptMatches(chat, uid, messageId, through))
      return false;
    final last = chat['lastMessageAt'];
    if (last is! Timestamp) return false;
    if (support) {
      tx.update(ref, {
        'unread.$uid': 0,
        'lastRead.$uid': NovaField.serverTimestamp(),
      });
    } else {
      final user = (await tx.get(db.collection('users').doc(uid))).data();
      final prefs = user?['nchatPrefs'];
      tx.update(ref, {
        'unread.$uid': 0,
        'lastDelivered.$uid': last,
        if (prefs is! Map || prefs['sendReadReceipts'] != false)
          'lastRead.$uid': last,
      });
    }
    return true;
  });
}
