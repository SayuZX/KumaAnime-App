import 'dart:async';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/chatService.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/services/space_service.dart';

class InvitationRepository {
  InvitationRepository(this.uid);
  final String uid;

  Stream<List<NovaRow>> watch(int limit) =>
      Stream.multi((listener) {
        final invitations = NovaStore.instance
            .collection('users')
            .doc(uid)
            .collection('spaceInvites')
            .where(
              'expiresAt',
              isGreaterThan: DateTime.now().millisecondsSinceEpoch,
            )
            .orderBy('expiresAt', descending: true)
            .limit(limit);
        Timer? expiry;
        final subscription = invitations.snapshots().listen(
          (snapshot) {
            final docs = snapshot.docs;
            int expires(int index) => docs[index].get('expiresAt') as int;
            void publish() {
              expiry?.cancel();
              final now = DateTime.now().millisecondsSinceEpoch;
              var end = docs.length;
              while (end > 0 && expires(end - 1) <= now) {
                end--;
              }
              listener.add(end == docs.length ? docs : docs.sublist(0, end));
              if (end > 0)
                expiry = Timer(
                  Duration(milliseconds: expires(end - 1) - now),
                  publish,
                );
            }

            publish();
          },
          onError: listener.addError,
          onDone: listener.close,
        );
        listener.onCancel = () {
          expiry?.cancel();
          return subscription.cancel();
        };
      });

  Future<void> decline(String roomId) async {
    if (uid != ChatService.instance.uid) return;
    await SpaceService.call('decline', id: roomId);
  }

  Future<bool> pending(Conversation room) async {
    final doc = await NovaStore.instance
        .collection('chats')
        .doc(room.id)
        .collection('requests')
        .doc(uid)
        .get(serverOnly: true);
    final request = doc.data();
    return request != null &&
        request['rules'] == room.rules &&
        request['visibility'] == room.visibility;
  }

  Future<bool> join(Conversation room) async {
    if (uid != ChatService.instance.uid) throw const ChatAccessDenied('');
    final result = await SpaceService.call(
      'join',
      id: room.id,
      data: {
        if (room.inviteToken.isNotEmpty) 'token': room.inviteToken,
        'accepted': true,
        'rules': room.rules,
      },
    );
    return switch (result['status']) {
      'joined' => true,
      'requested' => false,
      _ => throw const FormatException('Unexpected join status'),
    };
  }

  Future<Conversation?> resolve(String value) async {
    final chat = ChatService.instance;
    final raw = value.trim();
    if (uid != chat.uid || raw.isEmpty) return null;
    return chat.resolveInvite(
      raw.startsWith('@') ? 'https://n.chat/${raw.substring(1)}' : raw,
    );
  }
}
