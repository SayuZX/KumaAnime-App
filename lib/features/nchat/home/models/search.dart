import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/features/nchat/controllers/inbox_spaces.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum HomeSearchTab {
  all,
  chats,
  people,
  messages,
  groups,
  communities,
  clans,
  media,
  files,
  links,
  audio;

  String label(AppLocalizations loc) => switch (this) {
    all => loc.msgFilterAll,
    chats => loc.ncTabChats,
    people => loc.homePeople,
    messages => loc.ncTabMessages,
    groups => loc.novaInboxGroups,
    communities => loc.homeCommunities,
    clans => loc.homeClans,
    media => loc.ncMedia,
    files => loc.homeFiles,
    links => loc.homeLinks,
    audio => loc.pcAudioFx,
  };

  bool get messagesOnly => switch (this) {
    messages || media || files || links || audio => true,
    _ => false,
  };

  bool includes(Conversation room) => switch (this) {
    all || chats => true,
    groups => InboxSpace.of(room) == InboxSpace.groups,
    communities => InboxSpace.of(room) == InboxSpace.communities,
    clans => room.isClanChat,
    _ => false,
  };
}

typedef HomeHit = ({Conversation room, ChatMessage message});

class HomeSearchIndex {
  static final _url = RegExp(r'(?:https?://|www\.)\S+', caseSensitive: false);
  final _text = <String, String>{};
  final _messages = <String, Map<String, ({HomeHit hit, String text})>>{};

  void addRoom(
    Conversation room,
    String uid,
    Map<String, String>? peer,
    String nickname,
  ) {
    _text[room.id] = [
      nickname,
      room.name,
      room.description,
      room.publicSlug,
      room.clanId,
      if (room.kind == 'direct') room.otherParticipant(uid),
      if (peer != null) ...[peer['nickname'], peer['username']],
    ].whereType<String>().join('\n').toLowerCase();
  }

  void removeRoom(String id) {
    _text.remove(id);
    _messages.remove(id);
  }

  bool matches(String id, String folded) =>
      _text[id]?.contains(folded) ?? false;

  static bool visible(Conversation room, ChatMessage message, String uid) {
    final cutoff = room.clearedAt[uid];
    return room.participants.contains(uid) &&
        !room.isHiddenFor(uid) &&
        !message.deleted &&
        !(room.lastMessageType == 'deleted' &&
            room.lastMessageId == message.id) &&
        !message.isHiddenFor(uid) &&
        (cutoff == null || message.createdAt?.isAfter(cutoff) == true);
  }

  static String _body(ChatMessage message) {
    final name = message.extras['fileName'];
    return name == null
        ? message.text.toLowerCase()
        : '${message.text}\n$name'.toLowerCase();
  }

  static bool contains(ChatMessage message, String folded) =>
      folded.isEmpty || _body(message).contains(folded);

  void addMessages(
    Conversation room,
    String uid,
    Iterable<ChatMessage> messages,
  ) {
    final entries = _messages.putIfAbsent(room.id, () => {});
    for (final message in messages) {
      if (!visible(room, message, uid)) {
        entries.remove(message.id);
        continue;
      }
      entries[message.id] = (
        hit: (room: room, message: message),
        text: _body(message),
      );
    }
  }

  Iterable<HomeHit> search(
    HomeSearchTab tab,
    String folded,
    DateTime? day,
  ) sync* {
    for (final item in _messages.values.expand((room) => room.values)) {
      final m = item.hit.message;
      if (m.isExpired || !item.text.contains(folded)) continue;
      if (day != null) {
        final local = m.createdAt?.toLocal();
        if (local == null ||
            local.year != day.year ||
            local.month != day.month ||
            local.day != day.day)
          continue;
      }
      final match = switch (tab) {
        HomeSearchTab.media => const {
          MessageType.image,
          MessageType.video,
          MessageType.gif,
          MessageType.sticker,
        }.contains(m.type),
        HomeSearchTab.files => m.type == MessageType.file,
        HomeSearchTab.links => _url.hasMatch(m.text),
        HomeSearchTab.audio => m.type == MessageType.audio,
        HomeSearchTab.all || HomeSearchTab.messages => true,
        _ => false,
      };
      if (match) yield item.hit;
    }
  }
}

String searchSnippet(String text, String query) {
  if (text.isEmpty || query.isEmpty) return text;
  final hit = RegExp(
    RegExp.escape(query),
    caseSensitive: false,
    unicode: true,
  ).firstMatch(text);
  if (hit == null || hit.start <= 28) return text;
  var start = hit.start - 20;
  if ((text.codeUnitAt(start) & 0xfc00) == 0xdc00) start--;
  return '…${text.substring(start)}';
}
