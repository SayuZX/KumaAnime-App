import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/messages/kit/nchatRichText.dart';

ImageProvider? chatImageProvider(String value) {
  if (value.startsWith('data:')) {
    try {
      return MemoryImage(base64Decode(value.split(',').last));
    } catch (_) {
      return null;
    }
  }
  if (value.startsWith('http')) return NetworkImage(value);
  return null;
}

String messagePreview(AppLocalizations loc, ChatMessage message) {
  if (message.deleted) return loc.msgPreviewDeleted;
  switch (nchatAttachSubtypeOf(message)) {
    case NChatAttachSubtype.location:
      return loc.ncPreviewLocation;
    case NChatAttachSubtype.poll:
      final poll = nchatPollOf(message);
      return poll == null || poll.question.isEmpty
          ? loc.ncPreviewPoll
          : '${loc.ncPreviewPoll}: ${poll.question}';
    case NChatAttachSubtype.checklist:
      final list = nchatChecklistOf(message);
      return list == null || list.title.isEmpty
          ? loc.ncPreviewChecklist
          : '${loc.ncPreviewChecklist}: ${list.title}';
    case NChatAttachSubtype.share:
      final share = nchatShareOf(message);
      return share == null
          ? loc.ncPreviewShare
          : '${loc.ncPreviewShare}: ${share.title}';
  }
  switch (message.type) {
    case MessageType.image:
      return loc.msgPreviewPhoto;
    case MessageType.video:
      return loc.msgPreviewVideo;
    case MessageType.audio:
      return loc.msgPreviewVoice;
    case MessageType.gif:
      return loc.msgPreviewGif;
    case MessageType.sticker:
      return message.text.isNotEmpty
          ? "${loc.msgPreviewSticker} ${message.text}"
          : loc.msgPreviewSticker;
    case MessageType.file:
      return loc.msgPreviewFile;
    case MessageType.text:
      return nchatStripFormatting(message.text);
  }
}

String conversationPreview(AppLocalizations loc, Conversation conversation) {
  switch (conversation.lastMessageType) {
    case 'deleted':
      return loc.msgPreviewDeleted;
    case 'video':
      return loc.msgPreviewVideo;
    case 'audio':
      return loc.msgPreviewVoice;
    case 'image':
      return loc.msgPreviewPhoto;
    case 'gif':
      return loc.msgPreviewGif;
    case 'sticker':
      return loc.msgPreviewSticker;
    case 'file':
      return loc.msgPreviewFile;
    default:
      // Previews are plain text: stripping here also cleans rows written
      // before this ran, which a write-side fix would have missed.
      return nchatStripFormatting(conversation.lastMessage);
  }
}

String conversationTimeLabel(
  AppLocalizations loc,
  DateTime? time, {
  DateTime? now,
}) {
  if (time == null) return '';
  final local = time.toLocal();
  final today = now?.toLocal() ?? DateTime.now();
  if (DateUtils.isSameDay(local, today)) {
    return DateFormat.Hm(loc.localeName).format(local);
  }
  // Count calendar boundaries, not 24-hour periods across a DST change.
  final days = DateTime.utc(
    today.year,
    today.month,
    today.day,
  ).difference(DateTime.utc(local.year, local.month, local.day)).inDays;
  if (days == 1) return loc.labelAiringTimeYesterday;
  if (days > 1 && days < 7) return DateFormat.E(loc.localeName).format(local);
  if (today.year != local.year)
    return DateFormat.yMd(loc.localeName).format(local);
  return DateFormat.Md(loc.localeName).format(local);
}

String presenceLine(
  AppLocalizations loc,
  Map<String, dynamic>? presence, {
  bool typing = false,
}) {
  if (typing) return loc.msgTyping;
  final prefs = presence?['nchatPrefs'];
  if (prefs is Map && prefs['presence'] == 'offline') return '';
  if (nchatOnline(presence)) return loc.msgOnline;
  if (prefs is Map && prefs['showLastSeen'] == false) return '';
  final rawLastSeen = presence?['lastSeen'];
  DateTime? lastSeen;
  if (rawLastSeen is DateTime) {
    lastSeen = rawLastSeen;
  } else if (rawLastSeen != null) {
    try {
      lastSeen = rawLastSeen.toDate();
    } catch (_) {}
  }
  if (lastSeen == null) return '';
  final diff = DateTime.now().difference(lastSeen);
  if (diff.inMinutes < 1) return loc.msgJustNow;
  if (diff.inHours < 1) return loc.msgLastSeenMinutes(diff.inMinutes);
  if (diff.inDays < 1) return loc.msgLastSeenHours(diff.inHours);
  return loc.msgLastSeenDays(diff.inDays);
}

class ChatAvatar extends StatelessWidget {
  final String avatar;
  final String nickname;
  final double radius;
  final bool online;
  final String? userId;
  final String decorationId;
  final String frameId;
  final String? decorationUrl;
  final Color? ring;

  const ChatAvatar({
    super.key,
    required this.avatar,
    required this.nickname,
    this.radius = 26,
    this.online = false,
    this.userId,
    this.decorationId = '',
    this.frameId = '',
    this.decorationUrl,
    this.ring,
  });

  @override
  Widget build(BuildContext context) => FluentAvatar(
    avatar: avatar,
    name: nickname,
    size: radius * 2,
    online: online,
    userId: userId,
    inChat: true,
    decorationId: decorationId,
    frameId: frameId,
    decorationUrl: decorationUrl,
    ring: ring,
  );
}
