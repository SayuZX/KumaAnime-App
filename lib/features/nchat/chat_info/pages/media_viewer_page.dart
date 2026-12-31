import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/files/file_tile.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_actions.dart';
import 'package:kumaanime/features/nchat/chat_info/widgets/media/media_index.dart';
import 'package:kumaanime/features/nchat/forward/forward.dart';
import 'package:kumaanime/features/nchat/home/services/saved_messages.dart';
import 'package:kumaanime/features/nchat/media/viewers/once_viewer.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRoutes.dart';
import 'package:kumaanime/features/nchat/settings/storage/downloads.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/pages/messages/androidUserProfileSheet.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatGallery.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatTokens.dart';
import 'package:material_ui/material_ui.dart';

import 'shared_media_page.dart';

Stream<void> galleryRevocations({
  required String uid,
  required Stream<String?> owners,
  required Stream<Conversation?>? rooms,
  required DateTime? clearedAt,
}) => Stream<void>.multi((events) {
  final auth = owners.listen((owner) {
    if (owner != uid) events.add(null);
  });
  final membership = rooms?.listen(
    (room) {
      final cutoff = room?.clearedAt[uid];
      if (room == null ||
          !room.participants.contains(uid) ||
          room.isHiddenFor(uid) ||
          cutoff != null && (clearedAt == null || cutoff.isAfter(clearedAt))) {
        events.add(null);
      }
    },
    onError: (Object error) {
      if (error is ChatAccessDenied ||
          error is FirebaseException &&
              const {
                'permission-denied',
                'unauthenticated',
                'not-found',
              }.contains(error.code)) {
        events.add(null);
      }
    },
  );
  events.onCancel = () async {
    await Future.wait([
      auth.cancel(),
      if (membership != null) membership.cancel(),
    ]);
  };
});

abstract final class NChatMediaViewer {
  static Future<void> open(
    BuildContext context, {
    required List<ChatMessage> messages,
    required ChatMessage initial,
    required Conversation room,
    ValueChanged<String>? onJump,
    ValueChanged<ChatMessage>? onReply,
    ValueChanged<ChatMessage>? onForward,
    ValueChanged<String>? onSenderInfo,
    ValueChanged<ChatMessage>? onDelete,
    Map<String, Map<String, String>> profiles = const {},
    required Object Function(ChatMessage) tagFor,
  }) async {
    final support = room.kind == 'support' || room.id.startsWith('support_');
    String? owner() =>
        support ? downloadOwner(room.id) : ChatService.instance.uid;
    final uid = owner();
    if (uid == null ||
        !support && (!room.participants.contains(uid) || room.isHiddenFor(uid)))
      return;
    final revoked = galleryRevocations(
      uid: uid,
      owners: FirebaseAuth.instance.userChanges().map((_) => owner()),
      rooms: support ? null : ChatService.instance.watchConversation(room.id),
      clearedAt: room.clearedAt[uid],
    );
    if (initial.extras['viewOnce'] == true) {
      if (!support && messages.any((m) => m.id == initial.id)) {
        await openOnceViewer(context, room, initial, uid, revoked, profiles);
      }
      return;
    }
    final byId = <String, ChatMessage>{
      for (final item in sharedAttachments(
        messages,
        SpaceMediaTab.visuals,
        uid,
        room.clearedAt[uid],
      ))
        item.message.id: item.message,
    };
    if (!byId.containsKey(initial.id)) {
      AppNotification.warning(AppLocalizations.of(context).ncmMissing);
      return;
    }
    final motion =
        !AppAnimations.disabled(context) && !NChatTokens.reduceMotion;
    final items = [
      for (final m in byId.values)
        NChatGalleryItem(
          id: m.id,
          url: m.mediaUrl,
          senderId: m.senderId,
          senderName: attachmentSender(m, profiles),
          senderAvatar: profiles[m.senderId]?['avatar'] ?? '',
          createdAt: m.createdAt?.toLocal(),
          caption: m.text,
          originLabel: room.name,
          canDelete: !support,
          video: m.type == MessageType.video,
          resolveDownload: () => NChatDownloads.instance.task(room.id, m),
          heroTag: motion ? tagFor(m) : null,
        ),
    ];
    bool current() => context.mounted && owner() == uid;
    await NChatGalleryViewer.open(
      context,
      items: items,
      accessRevoked: revoked,
      onReply: onReply == null || support
          ? null
          : (item) {
              if (current()) onReply(byId[item.id]!);
            },
      onFavorite: support
          ? null
          : (item) async {
              if (current() && byId[item.id]!.expiresAt == null) {
                await SavedMessages.toggle(context, room.id, item.id);
              }
            },
      isFavorite: (item) => SavedMessages.contains(room.id, item.id),
      onViewAll: support
          ? null
          : (_) {
              if (!current()) return;
              NChatRoutes.push<void>(
                context,
                NChatSharedMediaPage(
                  room: room,
                  onJump: onJump == null
                      ? null
                      : (id) {
                          if (!current()) return;
                          Navigator.of(context).pop();
                          onJump(id);
                        },
                ),
              );
            },
      initialIndex: items.indexWhere((item) => item.id == initial.id),
      onSave: !canSaveNChatMedia
          ? null
          : (item) {
              if (current()) saveMediaBatch(context, room.id, [byId[item.id]!]);
            },
      onDownload: (item) {
        if (!current()) return;
        final task = item.download!;
        if (!task.running && task.file == null) task.start();
        showNChatDownloads(context, room);
      },
      onInfo: (item) {
        if (current())
          mediaInformation(context, byId[item.id]!, item.senderName);
      },
      onShare: (item) {
        if (current()) shareNChatAttachment(context, task: item.download);
      },
      onForward: support
          ? null
          : (item) {
              if (!current()) return;
              final message = byId[item.id]!;
              if (onForward != null) {
                onForward(message);
              } else {
                showNChatForward(
                  context,
                  conversationId: room.id,
                  messages: [message],
                );
              }
            },
      onSenderInfo: support
          ? null
          : (item) {
              if (!current()) return;
              if (onSenderInfo != null) {
                onSenderInfo(item.senderId);
              } else {
                AndroidUserProfileSheet.show(
                  context,
                  peerUid: item.senderId,
                  peerInfo: profiles[item.senderId] ?? const {},
                );
              }
            },
      onJump: support
          ? null
          : (item) {
              if (current()) jumpToMedia(context, room, item.id, onJump);
            },
      onDelete: support
          ? null
          : (item) {
              if (!current()) return;
              final message = byId[item.id]!;
              if (onDelete != null) {
                onDelete(message);
              } else {
                deleteNChatMedia(context, room, message);
              }
            },
    );
  }
}
