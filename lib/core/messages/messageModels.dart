import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/features/nchat/permissions/space_permissions.dart';

DateTime? _messageTime(dynamic value) => switch (value) {
  Timestamp stamp => stamp.toDate(),
  String raw => DateTime.tryParse(raw),
  int ms when ms > 0 && ms <= 8640000000000000 =>
    DateTime.fromMillisecondsSinceEpoch(ms),
  _ => null,
};

enum MessageType {
  text,
  image,
  video,
  audio,
  gif,
  sticker,
  file;

  static MessageType fromName(String? name) {
    return MessageType.values.firstWhere(
      (t) => t.name == name,
      orElse: () => MessageType.text,
    );
  }
}

class ChatMessage {
  final String id;
  final String senderId;
  final MessageType type;
  final String text;
  final String mediaUrl;
  final String replyToId;
  final String replyPreview;
  final Map<String, List<String>> reactions;
  final bool edited;
  final bool deleted;
  final List<String> hiddenFor;
  final DateTime? createdAt;
  final DateTime? expiresAt;
  final Map<String, dynamic> extras;

  const ChatMessage({
    required this.id,
    required this.senderId,
    this.type = MessageType.text,
    this.text = '',
    this.mediaUrl = '',
    this.replyToId = '',
    this.replyPreview = '',
    this.reactions = const {},
    this.edited = false,
    this.deleted = false,
    this.hiddenFor = const [],
    this.createdAt,
    this.expiresAt,
    this.extras = const {},
  });

  bool get isExpired =>
      expiresAt != null && !expiresAt!.isAfter(DateTime.now());

  bool isHiddenFor(String uid) =>
      isExpired || (uid.isNotEmpty && hiddenFor.contains(uid));

  factory ChatMessage.fromMap(Map<String, dynamic> data, String id) {
    final rawReactions = data['reactions'];
    final reactions = <String, List<String>>{};
    if (rawReactions is Map) {
      rawReactions.forEach((k, v) {
        if (v is List) {
          reactions[k.toString()] = v.map((e) => e.toString()).toList();
        }
      });
    }
    const extraKeys = <String>[
      'albumId',
      'forwardCaption',
      'subtype',
      'duration',
      'fileName',
      'fileSize',
      'mediaQuality',
      'mime',
      'viewOnce',
      'viewedBy',
      'noForward',
      'canReshare',
      'videoStart',
      'videoEnd',
      'videoMuted',
      'mediaPrepared',
      'forwardedFrom',
      'forwardedFromName',
      'forwardedMessageType',
      'clientMessageId',
      'replySenderId',
      'replySenderName',
      'eventKind',
      'width',
      'height',
      'waveform',
      'hideSender',
      'senderName',
      'senderRole',
      'senderAvatar',
      'suppressNotification',
      'callType',
      'callStatus',
      'callId',
      'location',
      'poll',
      'pollVotes',
      'checklist',
      'checklistDone',
      'share',
    ];
    final extras = <String, dynamic>{};
    if (data['type'] == 'sticker') {
      for (final key in const ['stickerId', 'packId', 'format', 'thumbnail']) {
        if (data[key] case final String value when value.isNotEmpty) extras[key] = value;
      }
      if (data['assetVersion'] case final int version when version > 0) extras['assetVersion'] = version;
      if (data['animated'] case final bool animated) extras['animated'] = animated;
    }
    if (data['mediaForward'] case Map forward) {
      extras['mediaForward'] = Map<String, dynamic>.from(forward);
    }
    final thumbnail = data['thumbnailUrl'];
    if (data['viewOnce'] != true &&
        thumbnail is String &&
        thumbnail.isNotEmpty &&
        thumbnail.length <= 8192 &&
        const {'image', 'video', 'gif'}.contains(data['type'])) {
      final uri = Uri.tryParse(thumbnail);
      final source = Uri.tryParse(data['mediaUrl']?.toString() ?? '');
      if (uri != null &&
          source != null &&
          source.scheme == 'https' &&
          source.port == 443 &&
          source.userInfo.isEmpty &&
          uri.scheme == 'https' &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty &&
          !uri.authority.contains('@') &&
          uri.port == 443 &&
          uri.host == source.host) {
        extras['thumbnailUrl'] = thumbnail;
      }
    }
    for (final key in extraKeys) {
      final value = data[key];
      if (value != null) extras[key] = value;
    }
    return ChatMessage(
      id: id,
      senderId: (data['senderId'] ?? '').toString(),
      type: MessageType.fromName(data['type']?.toString()),
      text: (data['text'] ?? '').toString(),
      mediaUrl: (data['mediaUrl'] ?? '').toString(),
      replyToId: (data['replyToId'] ?? '').toString(),
      replyPreview: (data['replyPreview'] ?? '').toString(),
      reactions: reactions,
      edited: data['edited'] == true,
      deleted: data['deleted'] == true,
      hiddenFor: (data['hiddenFor'] is List)
          ? (data['hiddenFor'] as List).map((e) => e.toString()).toList()
          : const [],
      createdAt: _messageTime(data['createdAt']),
      expiresAt: _messageTime(data['expiresAt']),
      extras: extras,
    );
  }

  String get forwardedSenderId => hidesForwardedSender
      ? ''
      : (extras['forwardedFrom'] ?? '').toString().trim();

  String get forwardedSenderName => hidesForwardedSender
      ? ''
      : (extras['forwardedFromName'] ?? '').toString().trim();

  bool get hidesForwardedSender => extras['hideSender'] == true;

  bool get isForwarded =>
      hidesForwardedSender ||
      forwardedSenderId.isNotEmpty ||
      forwardedSenderName.isNotEmpty ||
      (extras['forwardedMessageType'] ?? '').toString().isNotEmpty;

  MessageType get forwardedMessageType {
    final raw = (extras['forwardedMessageType'] ?? '').toString();
    return MessageType.values.firstWhere(
      (candidate) => candidate.name == raw,
      orElse: () => type,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'senderId': senderId,
      'type': type.name,
      'text': text,
      'mediaUrl': mediaUrl,
      'replyToId': replyToId,
      'replyPreview': replyPreview,
      'reactions': reactions,
      'edited': edited,
      'deleted': deleted,
      'hiddenFor': hiddenFor,
      'createdAt': createdAt?.toIso8601String(),
      if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
      ...extras,
    };
  }

  String get preview {
    if (deleted) return "Pesan dihapus";
    switch (type) {
      case MessageType.image:
        return "📷 Foto";
      case MessageType.video:
        return "🎥 Video";
      case MessageType.audio:
        return "🎤 Pesan suara";
      case MessageType.gif:
        return "🎬 GIF";
      case MessageType.sticker:
        return "🩵 Stiker";
      case MessageType.file:
        return "📎 File";
      case MessageType.text:
        return text;
    }
  }
}

class ForwardedMessageMetadata {
  const ForwardedMessageMetadata({
    required this.hideSender,
    this.senderId = '',
    this.senderName = '',
    required this.messageType,
  });

  final bool hideSender;
  final String senderId;
  final String senderName;
  final MessageType messageType;

  static String _safeSenderName(String value) =>
      String.fromCharCodes(value.trim().runes.take(80));

  factory ForwardedMessageMetadata.fromMessage(
    ChatMessage message, {
    required String resolvedSenderName,
    bool hideSender = false,
  }) {
    final shouldHide = hideSender || message.hidesForwardedSender;
    if (shouldHide) {
      return ForwardedMessageMetadata(
        hideSender: true,
        messageType: message.forwardedMessageType,
      );
    }

    return ForwardedMessageMetadata(
      hideSender: false,
      senderId: message.forwardedSenderId.isNotEmpty
          ? message.forwardedSenderId
          : message.isForwarded
          ? ''
          : message.senderId,
      senderName: message.forwardedSenderName.isNotEmpty
          ? _safeSenderName(message.forwardedSenderName)
          : message.isForwarded
          ? ''
          : _safeSenderName(resolvedSenderName),
      messageType: message.forwardedMessageType,
    );
  }

  Map<String, dynamic> toMap() {
    if (hideSender) {
      return const {'hideSender': true};
    }
    return {
      if (senderId.isNotEmpty) 'forwardedFrom': senderId,
      if (senderName.isNotEmpty) 'forwardedFromName': senderName,
      'forwardedMessageType': messageType.name,
    };
  }
}

class Conversation {
  final String id;
  final List<String> participants;
  final String kind;
  final String name;
  final String description;
  final String avatar;
  final String visibility;
  final String ownerId;
  final String requesterId;
  final List<String> admins;
  final List<String> moderators;
  final List<String> mutedMembers;
  final DateTime? createdAt;
  final String postingPolicy;
  final int slowModeSeconds;
  final int disappearSeconds;
  final Map<String, DateTime> restrictedUntil;
  final Map<String, DateTime> recording;
  final List<String> _lastMentions;
  final Map<String, String> memberRoles;
  final Map<String, Map<String, dynamic>> customRoles;
  final String banner;
  final String welcome;
  final String rules;
  final String theme;
  final List<String> interests;
  final bool verification;
  final String inviteToken;
  final DateTime? lastBoardAt;
  final String publicSlug;
  final String privateToken;
  final int subscriberCount;
  final Map<String, String> roleNames;
  final String lastMessageId;
  final String _lastMessage;
  final String _lastMessageType;
  final String lastSenderId;
  final DateTime? lastMessageAt;
  final DateTime? lastMessageExpiresAt;
  final Map<String, int> unread;
  final Map<String, DateTime> typing;
  final Map<String, DateTime> lastRead;
  final Map<String, DateTime> lastDelivered;
  final Map<String, DateTime> clearedAt;
  final List<String> pinnedMessageIds;
  final List<String> hiddenFor;
  final bool verified;
  final String clanId;

  const Conversation({
    required this.id,
    required this.participants,
    this.hiddenFor = const [],
    this.verified = false,
    this.clanId = '',
    this.kind = 'direct',
    this.name = '',
    this.description = '',
    this.avatar = '',
    this.visibility = 'private',
    this.ownerId = '',
    this.requesterId = '',
    this.admins = const [],
    this.moderators = const [],
    this.mutedMembers = const [],
    this.createdAt,
    this.postingPolicy = 'members',
    this.slowModeSeconds = 0,
    this.disappearSeconds = 0,
    this.restrictedUntil = const {},
    this.recording = const {},
    List<String> lastMentions = const [],
    this.memberRoles = const {},
    this.customRoles = const {},
    this.banner = '',
    this.welcome = '',
    this.rules = '',
    this.theme = '',
    this.interests = const [],
    this.verification = false,
    this.inviteToken = '',
    this.lastBoardAt,
    this.publicSlug = '',
    this.privateToken = '',
    this.subscriberCount = 0,
    this.roleNames = const {},
    this.lastMessageId = '',
    String lastMessage = '',
    String lastMessageType = '',
    this.lastSenderId = '',
    this.lastMessageAt,
    this.lastMessageExpiresAt,
    this.unread = const {},
    this.typing = const {},
    this.lastRead = const {},
    this.lastDelivered = const {},
    this.clearedAt = const {},
    this.pinnedMessageIds = const [],
  }) : _lastMessage = lastMessage,
       _lastMessageType = lastMessageType,
       _lastMentions = lastMentions;

  bool get lastMessageExpired =>
      lastMessageExpiresAt != null &&
      !lastMessageExpiresAt!.isAfter(DateTime.now());
  String get lastMessage => lastMessageExpired ? '' : _lastMessage;
  String get lastMessageType => lastMessageExpired ? '' : _lastMessageType;
  List<String> get lastMentions =>
      lastMessageExpired ? const [] : _lastMentions;

  factory Conversation.fromMap(Map<String, dynamic> data, String id) {
    Map<String, DateTime> parseTimeMap(dynamic raw) {
      final out = <String, DateTime>{};
      if (raw is Map) {
        raw.forEach((k, v) {
          final date = _messageTime(v);
          if (date != null) out[k.toString()] = date;
        });
      }
      return out;
    }

    final unread = <String, int>{};
    if (data['unread'] is Map) {
      (data['unread'] as Map).forEach((k, v) {
        if (v is int) unread[k.toString()] = v;
      });
    }

    List<String> strings(dynamic raw) => raw is List
        ? raw.whereType<String>().toList(growable: false)
        : const [];
    final custom = data['customRoles'];
    final assignments = data['memberRoles'];

    return Conversation(
      id: id,
      participants: (data['participants'] is List)
          ? (data['participants'] as List).map((e) => e.toString()).toList()
          : [],
      kind: (data['kind'] ?? 'direct').toString(),
      name: (data['name'] ?? data['title'] ?? '').toString(),
      description: (data['description'] ?? '').toString(),
      avatar: (data['avatar'] ?? data['avatarUrl'] ?? '').toString(),
      visibility: (data['visibility'] ?? 'private').toString(),
      ownerId: (data['ownerId'] ?? '').toString(),
      requesterId: (data['requesterId'] ?? '').toString(),
      admins: (data['admins'] is List)
          ? (data['admins'] as List).map((e) => e.toString()).toList()
          : [],
      banner: (data['banner'] ?? data['bannerUrl'] ?? '').toString(),
      welcome: (data['welcome'] ?? '').toString(),
      rules: (data['rules'] ?? '').toString(),
      theme: (data['theme'] ?? '').toString(),
      verification: data['verification'] == true,
      inviteToken: (data['inviteToken'] ?? '').toString(),
      interests: strings(data['interests']),
      moderators: strings(data['moderators']),
      mutedMembers: strings(data['mutedMembers']),
      memberRoles: assignments is Map
          ? Map<String, String>.from(assignments)
          : const {},
      customRoles: custom is Map
          ? {
              for (final entry in custom.entries)
                if (entry.value is Map)
                  '${entry.key}': Map<String, dynamic>.from(entry.value as Map),
            }
          : const {},
      lastBoardAt: _messageTime(data['lastBoardAt']),
      createdAt: _messageTime(data['createdAt']),
      postingPolicy: (data['postingPolicy'] ?? 'members').toString(),
      slowModeSeconds: data['slowModeSeconds'] is int
          ? data['slowModeSeconds']
          : 0,
      disappearSeconds: data['disappearSeconds'] is int
          ? data['disappearSeconds']
          : 0,
      restrictedUntil: parseTimeMap(data['restrictedUntil']),
      recording: parseTimeMap(data['recording']),
      lastMentions: strings(data['lastMentions']),
      publicSlug: (data['publicSlug'] ?? '').toString(),
      privateToken: (data['privateToken'] ?? '').toString(),
      subscriberCount: data['subscriberCount'] is num
          ? (data['subscriberCount'] as num).toInt()
          : int.tryParse('${data['subscriberCount'] ?? 0}') ?? 0,
      roleNames: data['roleNames'] is Map
          ? (data['roleNames'] as Map).map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            )
          : const {},
      lastMessageId: (data['lastMessageId'] ?? '').toString(),
      lastMessage: (data['lastMessage'] ?? '').toString(),
      lastMessageType: (data['lastMessageType'] ?? '').toString(),
      lastSenderId: (data['lastSenderId'] ?? '').toString(),
      lastMessageAt: _messageTime(data['lastMessageAt']),
      lastMessageExpiresAt: _messageTime(data['lastMessageExpiresAt']),
      unread: unread,
      typing: parseTimeMap(data['typing']),
      lastRead: parseTimeMap(data['lastRead']),
      lastDelivered: parseTimeMap(data['lastDelivered']),
      clearedAt: parseTimeMap(data['clearedAt']),
      pinnedMessageIds: (data['pinnedMessageIds'] is List)
          ? (data['pinnedMessageIds'] as List).map((e) => e.toString()).toList()
          : [],
      hiddenFor: (data['hiddenFor'] is List)
          ? (data['hiddenFor'] as List).map((e) => e.toString()).toList()
          : [],
      verified: data['verified'] == true,
      clanId: (data['clanId'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'participants': participants,
      'kind': kind,
      'name': name,
      'description': description,
      'avatar': avatar,
      'visibility': visibility,
      'ownerId': ownerId,
      if (requesterId.isNotEmpty) 'requesterId': requesterId,
      'admins': admins,
      if (moderators.isNotEmpty) 'moderators': moderators,
      if (mutedMembers.isNotEmpty) 'mutedMembers': mutedMembers,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      if (postingPolicy != 'members') 'postingPolicy': postingPolicy,
      if (slowModeSeconds > 0) 'slowModeSeconds': slowModeSeconds,
      if (disappearSeconds > 0) 'disappearSeconds': disappearSeconds,
      if (restrictedUntil.isNotEmpty)
        'restrictedUntil': restrictedUntil.map(
          (uid, until) => MapEntry(uid, until.millisecondsSinceEpoch),
        ),
      if (lastMentions.isNotEmpty) 'lastMentions': lastMentions,
      if (memberRoles.isNotEmpty) 'memberRoles': memberRoles,
      if (customRoles.isNotEmpty) 'customRoles': customRoles,
      if (banner.isNotEmpty) 'banner': banner,
      if (welcome.isNotEmpty) 'welcome': welcome,
      if (rules.isNotEmpty) 'rules': rules,
      if (theme.isNotEmpty) 'theme': theme,
      if (interests.isNotEmpty) 'interests': interests,
      if (verification) 'verification': true,
      if (lastBoardAt != null)
        'lastBoardAt': lastBoardAt!.toUtc().toIso8601String(),
      'publicSlug': publicSlug,
      'subscriberCount': subscriberCount,
      'roleNames': roleNames,
      'lastMessageId': lastMessageId,
      'lastRead': lastRead.map(
        (key, time) => MapEntry(key, time.toUtc().toIso8601String()),
      ),
      'lastDelivered': lastDelivered.map(
        (key, time) => MapEntry(key, time.toUtc().toIso8601String()),
      ),
      'clearedAt': clearedAt.map(
        (key, time) => MapEntry(key, time.toUtc().toIso8601String()),
      ),
      'lastMessage': lastMessage,
      'lastMessageType': lastMessageType,
      'lastSenderId': lastSenderId,
      'lastMessageAt': lastMessageAt?.toIso8601String(),
      if (lastMessageExpiresAt != null)
        'lastMessageExpiresAt': lastMessageExpiresAt!.toUtc().toIso8601String(),
      'unread': unread,
      'pinnedMessageIds': pinnedMessageIds,
      'hiddenFor': hiddenFor,
      'verified': verified,
      'clanId': clanId,
    };
  }

  String otherParticipant(String myUid) {
    return participants.firstWhere((p) => p != myUid, orElse: () => myUid);
  }

  bool get isClanChat => clanId.isNotEmpty;

  bool get targeted => inviteToken.length == 34 && inviteToken.startsWith('t_');

  bool isAdmin(String uid) =>
      uid.isNotEmpty &&
      (uid == ownerId || admins.contains(uid)) &&
      participants.contains(uid);

  bool isModerator(String uid) => permits(uid, 'moderate');

  bool isRestricted(String uid, {DateTime? at}) =>
      mutedMembers.contains(uid) ||
      restrictedUntil[uid]?.isAfter(at ?? DateTime.now()) == true;

  bool canPost(String uid, {DateTime? at}) {
    if (uid.isEmpty ||
        !participants.contains(uid) ||
        isRestricted(uid, at: at)) {
      return false;
    }
    if (kind == 'channel' && !permits(uid, 'announce')) return false;
    if (kind == 'direct' || isClanChat) return true;
    return switch (postingPolicy) {
      'admins' => isAdmin(uid),
      'moderators' => isModerator(uid),
      _ => true,
    };
  }

  bool permits(String uid, String permission) =>
      uid.isNotEmpty &&
      participants.contains(uid) &&
      SpacePermissions.allows(
        permission: permission,
        owner: ownerId == uid,
        admin: admins.contains(uid),
        isModerator: moderators.contains(uid),
        custom: customRoles[memberRoles[uid]]?['permissions'],
      );

  bool isHiddenFor(String uid) => uid.isNotEmpty && hiddenFor.contains(uid);

  bool isTypingFresh(String uid) {
    final t = typing[uid];
    if (t == null) return false;
    final age = DateTime.now().difference(t);
    return !age.isNegative && age < const Duration(seconds: 6);
  }

  bool hasTypingPeer(String myUid) =>
      typing.keys.any((id) => id != myUid && isTypingFresh(id) && canPost(id));

  bool get isDiscussion =>
      id.startsWith('discussion_') && kind == 'group' && ownerId.isEmpty;

  bool clearedFor(String uid) {
    final cutoff = clearedAt[uid];
    return cutoff != null &&
        lastMessageAt != null &&
        !lastMessageAt!.isAfter(cutoff);
  }
}
