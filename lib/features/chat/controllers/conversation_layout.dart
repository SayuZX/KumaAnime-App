import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:material_ui/material_ui.dart';

/// The timeline is in reverse order. An unread rule, date, or service event
/// breaks the cluster on both sides, even for consecutive messages from me.
class ConversationLayout {
  const ConversationLayout(this.messages, this.unreadAnchor);

  final List<ChatMessage> messages;
  final String unreadAnchor;

  static String firstUnread(List<ChatMessage> rows, String myUid, int count) {
    var id = '';
    if (count <= 0) return id;
    for (final message in rows) {
      if (message.senderId == myUid) continue;
      id = message.id;
      if (--count == 0) break;
    }
    return id;
  }

  bool showsDate(int index) {
    final current = messages[index].createdAt;
    if (current == null) return false;
    if (index == messages.length - 1) return true;
    final older = messages[index + 1].createdAt;
    return older != null && !DateUtils.isSameDay(current.toLocal(), older.toLocal());
  }

  // A time gap can separate bubble corners without repeating the author.
  static bool sameSenderRun(ChatMessage older, ChatMessage newer, String unread) =>
      older.senderId.isNotEmpty &&
      older.senderId == newer.senderId &&
      (unread.isEmpty || newer.id != unread) &&
      nchatEventOf(older) == null &&
      nchatEventOf(newer) == null &&
      DateUtils.isSameDay(older.createdAt?.toLocal(), newer.createdAt?.toLocal());

  bool continuesSender(int index) =>
      index >= 0 &&
      index + 1 < messages.length &&
      sameSenderRun(messages[index + 1], messages[index], unreadAnchor);

  bool joinedBelow(int index) {
    if (!continuesSender(index - 1)) return false;
    final a = messages[index].createdAt;
    final b = messages[index - 1].createdAt;
    return a != null && b != null && b.difference(a) < const Duration(minutes: 3);
  }
}
