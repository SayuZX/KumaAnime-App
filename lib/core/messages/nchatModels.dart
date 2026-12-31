import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/messageModels.dart';

enum NChatKind { direct, group, channel, support }

enum NChatDelivery { sending, sent, delivered, read, failed }

enum NChatSubtype { normal, voice, video, event }

enum NChatEventKind {
  callIncoming,
  callOutgoing,
  callMissed,
  joined,
  left,
  pinned,
}

enum NChatStanding { allGood, limited, veryLimited, atRisk, suspended }

DateTime? _nchatDate(dynamic raw) {
  if (raw is DateTime) return raw;
  if (raw is Timestamp) return raw.toDate();
  if (raw is String) return DateTime.tryParse(raw);
  if (raw is int) {
    if (raw <= 0) return null;
    final ms = raw < 100000000000 ? raw * 1000 : raw;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  return null;
}

String _nchatString(dynamic raw) {
  if (raw == null) return '';
  if (raw is String) return raw;
  return raw.toString();
}

int _nchatInt(dynamic raw) {
  if (raw is int) return raw;
  if (raw is double) {
    if (raw.isNaN || raw.isInfinite) return 0;
    return raw.round();
  }
  if (raw is num) return raw.toInt();
  if (raw is String) {
    final parsed = int.tryParse(raw.trim());
    if (parsed != null) return parsed;
    final asDouble = double.tryParse(raw.trim());
    if (asDouble != null && !asDouble.isNaN && !asDouble.isInfinite) {
      return asDouble.round();
    }
  }
  return 0;
}

List<String> _nchatStringList(dynamic raw) {
  if (raw is List) {
    return raw
        .where((e) => e != null)
        .map((e) => _nchatString(e))
        .where((e) => e.isNotEmpty)
        .toList();
  }
  if (raw is String && raw.isNotEmpty) return [raw];
  return const [];
}

class NChatFolder {
  final String id;
  final String name;
  final String emoji;
  final String color;
  final List<String> conversationIds;
  final List<String> excludedConversationIds;

  const NChatFolder({
    required this.id,
    required this.name,
    this.emoji = '',
    this.color = 'teal',
    this.conversationIds = const [],
    this.excludedConversationIds = const [],
  });

  NChatFolder copyWith({
    String? name,
    String? emoji,
    String? color,
    List<String>? conversationIds,
    List<String>? excludedConversationIds,
  }) {
    return NChatFolder(
      id: id,
      name: name ?? this.name,
      emoji: emoji ?? this.emoji,
      color: color ?? this.color,
      conversationIds: conversationIds ?? this.conversationIds,
      excludedConversationIds:
          excludedConversationIds ?? this.excludedConversationIds,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'emoji': emoji,
      'color': color,
      'conversationIds': conversationIds,
      'excludedConversationIds': excludedConversationIds,
    };
  }

  factory NChatFolder.fromMap(Map<dynamic, dynamic> map) {
    return NChatFolder(
      id: _nchatString(map['id']),
      name: _nchatString(map['name']),
      emoji: _nchatString(map['emoji']),
      color: map['color'] == null || _nchatString(map['color']).isEmpty
          ? 'teal'
          : _nchatString(map['color']),
      conversationIds: _nchatStringList(map['conversationIds']),
      excludedConversationIds: _nchatStringList(map['excludedConversationIds']),
    );
  }
}

class NChatQuest {
  final String id;
  final String title;
  final String sponsor;
  final String bannerUrl;
  final String thumbUrl;
  final String description;
  final String multiplier;
  final int reward;
  final DateTime? endsAt;
  final bool sponsorVerified;

  const NChatQuest({
    required this.id,
    required this.title,
    this.sponsor = '',
    this.bannerUrl = '',
    this.thumbUrl = '',
    this.description = '',
    this.multiplier = '',
    this.reward = 0,
    this.endsAt,
    this.sponsorVerified = false,
  });

  factory NChatQuest.fromMap(Map<dynamic, dynamic> map, String id) {
    return NChatQuest(
      id: id,
      title: _nchatString(map['title']),
      sponsor: _nchatString(map['sponsor']),
      bannerUrl: _nchatString(map['bannerUrl']),
      thumbUrl: _nchatString(map['thumbUrl']),
      description: _nchatString(map['description']),
      multiplier: _nchatString(map['multiplier']),
      reward: _nchatInt(map['reward']),
      endsAt: _nchatDate(map['endsAt']),
      sponsorVerified: map['sponsorVerified'] == true,
    );
  }
}

class NChatConnection {
  final String platform;
  final String handle;
  final String url;
  final bool verified;

  const NChatConnection({
    required this.platform,
    required this.handle,
    this.url = '',
    this.verified = false,
  });

  factory NChatConnection.fromMap(Map<dynamic, dynamic> map) {
    return NChatConnection(
      platform: _nchatString(map['platform'] ?? map['type']),
      handle: _nchatString(map['handle'] ?? map['label']),
      url: _nchatString(map['url']),
      verified: map['verified'] == true,
    );
  }
}

NChatSubtype nchatSubtypeOf(ChatMessage m) {
  final raw = _nchatString(m.extras['subtype']).trim().toLowerCase();
  switch (raw) {
    case 'voice':
      return NChatSubtype.voice;
    case 'video':
      return NChatSubtype.video;
    case 'event':
      return NChatSubtype.event;
    default:
      return NChatSubtype.normal;
  }
}

NChatEventKind? nchatEventOf(ChatMessage m) {
  final raw = _nchatString(m.extras['eventKind']).trim();
  if (raw.isEmpty) return null;
  final normalized = raw.toLowerCase().replaceAll('_', '');
  switch (normalized) {
    case 'callincoming':
      return NChatEventKind.callIncoming;
    case 'calloutgoing':
      return NChatEventKind.callOutgoing;
    case 'callmissed':
      return NChatEventKind.callMissed;
    case 'joined':
      return NChatEventKind.joined;
    case 'left':
      return NChatEventKind.left;
    case 'pinned':
      return NChatEventKind.pinned;
    default:
      return null;
  }
}

/// A group receipt means every current recipient reached this message.
NChatDelivery nchatReceipt(
  Conversation conversation,
  String senderId,
  DateTime? createdAt,
) {
  if (createdAt == null) return NChatDelivery.sending;
  var recipient = false;
  var allRead = true;
  for (final id in conversation.participants) {
    if (id == senderId) continue;
    recipient = true;
    final read = conversation.lastRead[id];
    if (read != null && !createdAt.isAfter(read)) continue;
    allRead = false;
    final delivered = conversation.lastDelivered[id];
    if (delivered == null || createdAt.isAfter(delivered))
      return NChatDelivery.sent;
  }
  if (!recipient) return NChatDelivery.sent;
  return allRead ? NChatDelivery.read : NChatDelivery.delivered;
}

const nchatPresenceLifetime = Duration(seconds: 100);

DateTime? nchatOnlineUntil(Map<String, dynamic>? presence) {
  if (presence == null || presence['online'] != true) return null;
  final prefs = presence['nchatPrefs'];
  if (prefs is Map &&
      (prefs['presence'] == 'offline' || prefs['showOnline'] == false))
    return null;
  return _nchatDate(presence['onlineUntil']) ??
      _nchatDate(presence['lastSeen'])?.add(nchatPresenceLifetime);
}

bool nchatOnline(Map<String, dynamic>? presence) =>
    nchatOnlineUntil(presence)?.isAfter(DateTime.now()) ?? false;

int nchatDurationOf(ChatMessage m) => _nchatInt(m.extras['duration']);

String nchatFileNameOf(ChatMessage m) => _nchatString(m.extras['fileName']);

int nchatFileSizeOf(ChatMessage m) => _nchatInt(m.extras['fileSize']);

String nchatForwardedFromOf(ChatMessage m) =>
    _nchatString(m.extras['forwardedFrom']);

bool nchatHideSenderOf(ChatMessage m) => m.extras['hideSender'] == true;

List<int> nchatWaveformOf(ChatMessage m) {
  final raw = m.extras['waveform'];
  if (raw is! List) return const [];
  return raw
      .map((e) => _nchatInt(e).clamp(0, 100))
      .cast<int>()
      .toList(growable: false);
}

String nchatElapsedLabel(int millis) {
  final total = (millis / 1000).round();
  final minutes = total ~/ 60;
  final seconds = total % 60;
  return "$minutes:${seconds.toString().padLeft(2, '0')}";
}

String nchatFileSizeLabel(int bytes) {
  if (bytes <= 0) return '0 B';
  if (bytes < 1024) return '$bytes B';
  final kb = bytes / 1024;
  if (kb < 1024) return '${kb.round()} KB';
  final mb = kb / 1024;
  if (mb < 1024) return '${mb.toStringAsFixed(1)} MB';
  final gb = mb / 1024;
  return '${gb.toStringAsFixed(1)} GB';
}

NChatStanding nchatStandingFrom(String? raw) {
  final normalized = (raw ?? '').trim().toLowerCase().replaceAll('-', '_');
  return switch (normalized) {
    'active' || 'all_good' || 'allgood' => NChatStanding.allGood,
    'limited' => NChatStanding.limited,
    'very_limited' || 'verylimited' => NChatStanding.veryLimited,
    'at_risk' || 'atrisk' => NChatStanding.atRisk,
    'suspended' => NChatStanding.suspended,
    _ => throw const FormatException('Unknown account standing'),
  };
}

NChatKind nchatKindFrom(String? raw) {
  final normalized = (raw ?? '').trim().toLowerCase();
  switch (normalized) {
    case 'group':
    case 'community':
      return NChatKind.group;
    case 'channel':
      return NChatKind.channel;
    case 'support':
      return NChatKind.support;
    default:
      return NChatKind.direct;
  }
}
