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
    return older != null && !DateUtils.isSameDay(current, older);
  }

  bool joinedBelow(int index) {
    if (index < 1 || index >= messages.length) return false;
    final newer = messages[index - 1];
    final current = messages[index];
    if (newer.id == unreadAnchor ||
        newer.senderId != current.senderId ||
        nchatEventOf(newer) != null ||
        nchatEventOf(current) != null)
      return false;
    final a = current.createdAt;
    final b = newer.createdAt;
    return a != null &&
        b != null &&
        DateUtils.isSameDay(a, b) &&
        b.difference(a) < const Duration(minutes: 3);
  }
}
