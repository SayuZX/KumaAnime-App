import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';

enum ForwardSection { recent, favorites, friends, groups, communities, clan }

class NChatForwardTarget {
  const NChatForwardTarget({
    required this.conversationId,
    required this.name,
    this.avatar = '',
    this.decorationId = '',
    this.frameId = '',
    this.caption = '',
    this.kind = 'direct',
    this.peerUid = '',
    this.lastMessageAt,
    this.unreadCount = 0,
    this.friend = false,
    this.favorite = false,
    this.newDirect = false,
    this.searchAlias = '',
  });

  final String conversationId;
  final String name;
  final String avatar;
  final String decorationId;
  final String frameId;
  final String caption;
  final String kind;
  final String peerUid;
  final DateTime? lastMessageAt;
  final int unreadCount;
  final bool friend;
  final bool favorite;
  final bool newDirect;
  final String searchAlias;

  bool matches(ForwardSection section, String query) {
    final included = switch (section) {
      ForwardSection.recent => !newDirect || query.isNotEmpty,
      ForwardSection.favorites => favorite,
      ForwardSection.friends => friend,
      ForwardSection.groups => kind == 'group',
      ForwardSection.communities => kind == 'community' || kind == 'channel',
      ForwardSection.clan => kind == 'clan',
    };
    return included &&
        (query.isEmpty ||
            name.toLowerCase().contains(query) ||
            searchAlias.toLowerCase().contains(query) ||
            caption.toLowerCase().contains(query));
  }
}

class NChatForwardResult {
  const NChatForwardResult({
    required this.conversationIds,
    required this.hideSender,
    required this.hideCaption,
    this.caption = '',
  });

  final List<String> conversationIds;
  final bool hideSender;
  final bool hideCaption;
  final String caption;
}

bool _temporaryMedia(Object? value) {
  if (value is! String || !value.contains('?')) return false;
  final uri = Uri.tryParse(value);
  if (uri == null) return true;
  final keys = uri.queryParameters.keys.map((key) => key.toLowerCase()).toSet();
  return keys.contains('x-amz-signature') ||
      keys.contains('x-goog-signature') ||
      keys.contains('x-amz-expires') ||
      keys.contains('x-goog-expires') ||
      keys.contains('signature') &&
          (keys.contains('expires') || keys.contains('policy')) ||
      keys.contains('sig') && keys.contains('se');
}

bool canForwardMessage(ChatMessage message, String uid) =>
    message.id.isNotEmpty &&
    !message.deleted &&
    !message.isHiddenFor(uid) &&
    message.expiresAt == null &&
    message.extras['viewOnce'] != true &&
    (mediaIdOf(message.mediaUrl) == null
        ? message.extras['noForward'] != true
        : message.extras['canReshare'] == true &&
            const {MessageType.image, MessageType.video, MessageType.gif}.contains(message.type)) &&
    !(message.extras['location'] is Map &&
        (message.extras['location']['session'] != null ||
            message.extras['location']['ended'] == true)) &&
    !_temporaryMedia(message.mediaUrl) &&
    !(message.extras['share'] is Map &&
        (message.extras['share']['source'] == 'novaParty' ||
            _temporaryMedia(message.extras['share']['poster']) ||
            _temporaryMedia(message.extras['share']['refId']))) &&
    !message.extras.containsKey('eventKind') &&
    nchatSubtypeOf(message) != NChatSubtype.event;

bool hasForwardCaption(ChatMessage message) =>
    message.text.isNotEmpty &&
    (message.type != MessageType.text || message.extras['subtype'] == 'share');

ChatMessage forwardPreview(ChatMessage source, {required bool hideCaption}) {
  final extras = <String, dynamic>{
    for (final key in const [
      'subtype',
      'duration',
      'fileName',
      'fileSize',
      'width',
      'height',
      'waveform',
      'location',
      'checklist',
      'share',
    ])
      if (source.extras.containsKey(key)) key: source.extras[key],
  };
  final poll = source.extras['poll'];
  if (poll is Map) {
    extras['poll'] = {
      ...poll,
      'closed': false,
      if (poll['counts'] is List) ...{
        'counts': List<int>.filled((poll['counts'] as List).length, 0),
        'voters': 0,
      },
    };
  }
  return ChatMessage(
    id: source.id,
    senderId: source.senderId,
    type: source.type,
    text: hideCaption && hasForwardCaption(source) ? '' : source.text,
    mediaUrl: source.mediaUrl,
    extras: extras,
  );
}
