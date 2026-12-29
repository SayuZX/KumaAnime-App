import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/settings/controllers/settings.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/pages/messages/messageWidgets/chatCommon.dart';

import 'forward_models.dart';

class ForwardDirectory {
  const ForwardDirectory(this.targets, this.names, this.privateSource);

  final List<NChatForwardTarget> targets;
  final Map<String, String> names;
  final bool privateSource;

  String senderName(ChatMessage message) {
    if (message.hidesForwardedSender) return '';
    if (message.isForwarded) return message.forwardedSenderName;
    return (message.extras['senderName'] as String?) ??
        names[message.senderId] ??
        '';
  }

  static Future<ForwardDirectory> load(
    String owner,
    String sourceId,
    List<ChatMessage> messages,
    AppLocalizations loc,
  ) async {
    final chat = ChatService.instance;
    if (chat.uid != owner) throw ChatAccessDenied(sourceId);
    final rooms = await chat.fetchConversations();
    final source = rooms.where((room) => room.id == sourceId).firstOrNull;
    if (source == null ||
        source.isRestricted(owner) ||
        source.kind == 'support') {
      throw ChatAccessDenied(sourceId);
    }
    final privateSource =
        source.kind != 'direct' &&
        (source.visibility != 'public' || source.isClanChat) &&
        messages.any((message) => message.senderId != owner);
    final candidates = rooms
        .where(
          (room) =>
              (!privateSource || room.id == sourceId) &&
              const {
                'direct',
                'community',
                'group',
                'channel',
              }.contains(room.kind) &&
              room.canPost(owner),
        )
        .toList();
    final directRooms = {
      for (final room in rooms)
        if (room.kind == 'direct') room.otherParticipant(owner): room.id,
    };
    final friends = <String>{};
    if (!privateSource) {
      final snapshot = await NovaStore.instance
          .collection('users')
          .doc(owner)
          .collection('friends')
          .where('status', isEqualTo: 'accepted')
          .get(serverOnly: true);
      for (final doc in snapshot.docs) {
        if (doc.id != owner &&
            !chat.blocked.contains(doc.id) &&
            !chat.ignored.contains(doc.id)) {
          friends.add(doc.id);
        }
      }
    }
    if (chat.uid != owner) throw ChatAccessDenied(sourceId);
    final cards = await chat.peerCards({
      if (!privateSource) ...directRooms.keys,
      ...friends,
      for (final message in messages)
        if (!message.isForwarded && message.extras['senderName'] == null)
          message.senderId,
    });
    if (chat.uid != owner) throw ChatAccessDenied(sourceId);
    final settings = NChatSettings.instance;
    final favorites = settings.list('favorites').toSet();
    final showUnread = settings.flag('showUnread');
    final targets = <NChatForwardTarget>[];
    void addDirect(String peer, String id, [Conversation? room]) {
      if (peer == owner ||
          chat.blocked.contains(peer) ||
          chat.ignored.contains(peer))
        return;
      final profile = cards[peer];
      final alias = settings.text('nickname', room: id).trim();
      final name = profile?['nickname']?.trim() ?? '';
      final handle = profile?['username'] ?? '';
      final display = [
        alias,
        name,
        handle,
        room?.name ?? '',
        peer,
      ].firstWhere((value) => value.isNotEmpty);
      targets.add(
        NChatForwardTarget(
          conversationId: id,
          name: display,
          peerUid: peer,
          avatar: profile?['avatar'] ?? '',
          decorationId: profile?['decoration'] ?? '',
          frameId: profile?['frame'] ?? '',
          caption:
              room != null &&
                  settings.flag('messagePreview') &&
                  settings.flag('chatPreview', room: id) &&
                  !settings.flag('hidePreview', room: id)
              ? conversationPreview(loc, room)
              : handle.isEmpty
              ? loc.ncKindDirect
              : '@$handle',
          searchAlias: '$name @$handle',
          lastMessageAt: room?.lastMessageAt,
          unreadCount: showUnread ? room?.unread[owner] ?? 0 : 0,
          friend: friends.contains(peer),
          favorite: favorites.contains(id),
          newDirect: room == null,
        ),
      );
    }

    candidates.sort(
      (a, b) => (b.lastMessageAt?.microsecondsSinceEpoch ?? 0).compareTo(
        a.lastMessageAt?.microsecondsSinceEpoch ?? 0,
      ),
    );
    for (final room in candidates) {
      if (room.kind == 'direct') {
        addDirect(room.otherParticipant(owner), room.id, room);
        continue;
      }
      final kind = room.isClanChat ? 'clan' : room.kind;
      targets.add(
        NChatForwardTarget(
          conversationId: room.id,
          name: room.name,
          kind: kind,
          avatar: room.avatar,
          caption: switch (kind) {
            'clan' => loc.ncClan,
            'channel' => loc.ncKindChannel,
            'community' => loc.ncKindCommunity,
            _ => loc.ncKindGroup,
          },
          searchAlias: room.publicSlug,
          lastMessageAt: room.lastMessageAt,
          unreadCount: showUnread ? room.unread[owner] ?? 0 : 0,
          favorite: favorites.contains(room.id),
        ),
      );
    }
    for (final peer in friends) {
      if (!directRooms.containsKey(peer))
        addDirect(peer, chat.conversationIdWith(peer));
    }
    return ForwardDirectory(targets, {
      for (final entry in cards.entries)
        entry.key: entry.value['nickname'] ?? '',
    }, privateSource);
  }
}
