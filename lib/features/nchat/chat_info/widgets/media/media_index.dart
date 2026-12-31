import 'package:kumaanime/core/messages/attachmentModels.dart';
import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/calls/rooms/room_repository.dart'
    show RoomLink;
import 'package:kumaanime/features/nchat/invitations/space_link.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';
import 'package:kumaanime/features/nchat/settings/storage/media_policy.dart'
    show mediaExtension, mediaCategory, CacheCategory;
import 'package:kumaanime/l10n/generated/app_localizations.dart';

enum SpaceMediaTab {
  visuals,
  photos,
  videos,
  files,
  links,
  audio,
  voice,
  gifs,
  shared;

  bool get grid => switch (this) {
    visuals || photos || videos || gifs => true,
    _ => false,
  };

  List<String>? get messageTypes => switch (this) {
    visuals => const ['image', 'gif', 'video'],
    photos || gifs => const ['image', 'gif'],
    videos => const ['video'],
    files => const ['file'],
    voice || audio => const ['audio', 'file'],
    links || shared => null,
  };

  String label(AppLocalizations l) => switch (this) {
    visuals => l.ncmAll,
    photos => l.ncmPhotos,
    videos => l.ncmVideos,
    files => l.ncmFiles,
    links => l.ncmLinks,
    voice => l.ncmVoice,
    audio => l.ncmAudio,
    gifs => l.ncmGifs,
    shared => l.ncmShared,
  };
}

typedef SpaceAttachment = ({ChatMessage message, Uri uri});

final _web = RegExp(
  r'''(?<![\w@./-])(?:https?://|kumaanime://|n\.chat/|www\.)[^\s<>"']+''',
  caseSensitive: false,
);
final _tail = RegExp(r'[.,;:!?\]}]+$');
final _bare = RegExp(r'^(n\.chat/|www\.)', caseSensitive: false);
final _invalid = RegExp(r'[\s\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
final _invalidControl = RegExp(r'[\\\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]');
final _domain = RegExp(
  r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z][a-z0-9-]{1,62}$',
);

Uri? safeMediaUri(String value, {bool link = false}) {
  final raw = value.trim();
  if (raw.length > 8192 || _invalid.hasMatch(raw)) return null;
  final uri = Uri.tryParse(link && _bare.hasMatch(raw) ? 'https://$raw' : raw);
  if (uri == null || uri.userInfo.isNotEmpty || uri.authority.contains('@'))
    return null;
  if (uri.host == 'media.nchat.invalid') {
    return !link && mediaIdOf(raw) != null ? uri : null;
  }
  // Reject malformed UTF-8 before a renderer accesses decoded path segments.
  try {
    if (uri.pathSegments.any(_invalidControl.hasMatch)) return null;
    if (uri.scheme == 'kumaanime' &&
        uri.queryParameters.values.any(_invalidControl.hasMatch))
      return null;
  } on FormatException {
    return null;
  }
  if (link &&
      (uri.scheme == 'kumaanime' && uri.host == 'call' ||
          (uri.host == 'n.chat' || uri.host == 'www.n.chat') &&
              uri.pathSegments.firstOrNull == 'call' &&
              uri.pathSegments.length > 1)) {
    return RoomLink.parse(uri) == null ? null : uri;
  }
  if (link && uri.scheme == 'kumaanime' && !uri.hasPort) {
    if (uri.host == 'chat' || uri.host == 'join') {
      return SpaceLink.parse(raw) == null ? null : uri;
    }
    if (uri.host == 'info' &&
        (int.tryParse(uri.queryParameters['id'] ?? '') ?? 0) > 0)
      return uri;
    if (uri.host == 'clan' && (uri.queryParameters['invite'] ?? '').isNotEmpty)
      return uri;
    return null;
  }
  if (uri.scheme != 'https' && !(link && uri.scheme == 'http')) return null;
  if (!link && uri.port != 443 || uri.host == 'n.chat' && uri.hasPort)
    return null;
  if (!_domain.hasMatch(uri.host) ||
      uri.host.endsWith('.local') ||
      uri.host.endsWith('.localhost') ||
      uri.host.endsWith('.internal') ||
      uri.hasPort && (uri.port < 1 || uri.port > 65535))
    return null;
  if (uri.host == 'www.n.chat') return uri.replace(host: 'n.chat');
  return uri;
}

Uri? shareUri(NChatShareData share) {
  final ref = share.refId;
  if (share.source == 'novaContent' || share.source == 'novaParty') {
    final party = share.source == 'novaParty';
    final valid = party
        ? RegExp(
            r'^[A-Za-z0-9_-]{1,128}\.[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$',
          ).hasMatch(ref)
        : ref.length <= 512 &&
              RegExp(r'^[a-z0-9_-]{1,48}:(?!//)[^\\\s\x00-\x1f]+$')
                  .hasMatch(ref);
    return valid
        ? Uri(
            scheme: 'kumaanime',
            host: party ? 'party' : 'catalog',
            queryParameters: {'id': ref},
          )
        : null;
  }
  return switch (share.kind.name) {
    'article' || 'song' || 'playlist' => safeMediaUri(ref, link: true),
    'profile' =>
      RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(ref)
          ? Uri.https('n.chat', '/profile/$ref')
          : null,
    'community' =>
      RegExp(r'^[A-Za-z0-9_-]{2,128}$').hasMatch(ref)
          ? Uri.https('n.chat', '/$ref')
          : null,
    'anime' || 'episode' =>
      (int.tryParse(ref) ?? 0) <= 0
          ? null
          : Uri(
              scheme: 'kumaanime',
              host: 'info',
              queryParameters: {'id': ref},
            ),
    'film' => Uri(
      scheme: 'kumaanime',
      host: 'film',
      queryParameters: {'id': ref},
    ),
    _ => null,
  };
}

Iterable<Uri> messageLinks(ChatMessage message) sync* {
  final urls = <Uri>{};
  for (final match in _web.allMatches(message.text)) {
    var text = match[0]!.replaceFirst(_tail, '');
    var depth = 0;
    for (final char in text.codeUnits) {
      if (char == 40) depth++;
      if (char == 41) depth--;
    }
    var end = text.length;
    while (end > 0 && text.codeUnitAt(end - 1) == 41 && depth < 0) {
      end--;
      depth++;
    }
    if (end != text.length) text = text.substring(0, end);
    final uri = safeMediaUri(text, link: true);
    if (uri != null && urls.add(uri)) yield uri;
  }
  final share = nchatShareOf(message);
  if (share != null) {
    final uri = shareUri(share);
    if (uri != null && uri.host != 'film' && urls.add(uri)) yield uri;
  }
}

String mediaName(ChatMessage message) {
  final name = nchatFileNameOf(message).trim();
  if (name.isNotEmpty) {
    return name.replaceAll(RegExp(r'[\x00-\x1f\x7f\u202a-\u202e\u2066-\u2069]'), '');
  }
  if (mediaIdOf(message.mediaUrl) != null) return '';
  try {
    return Uri.tryParse(message.mediaUrl)?.pathSegments.lastOrNull ?? '';
  } on FormatException {
    return '';
  }
}

bool isNChatVisual(ChatMessage message) => switch (message.type) {
  MessageType.image || MessageType.video || MessageType.gif => true,
  _ => false,
};

bool isNChatVoice(ChatMessage message) =>
    mediaCategory(message) == CacheCategory.voice;

bool isNChatAudio(ChatMessage message) =>
    mediaCategory(message) == CacheCategory.audio;

bool _matches(ChatMessage message, SpaceMediaTab tab) {
  if (tab.grid) {
    if (!isNChatVisual(message)) return false;
    if (tab == SpaceMediaTab.visuals) return true;
    if (message.type == MessageType.video) return tab == SpaceMediaTab.videos;
    final gif =
        message.type == MessageType.gif || mediaExtension(message) == 'gif';
    return tab == (gif ? SpaceMediaTab.gifs : SpaceMediaTab.photos);
  }
  return switch (mediaCategory(message)) {
    CacheCategory.voice => tab == SpaceMediaTab.voice,
    CacheCategory.audio => tab == SpaceMediaTab.audio,
    _ => tab == SpaceMediaTab.files && message.type == MessageType.file,
  };
}

Iterable<SpaceAttachment> sharedAttachments(
  Iterable<ChatMessage> messages,
  SpaceMediaTab tab,
  String uid,
  DateTime? clearedAt,
) sync* {
  for (final message in messages) {
    if (message.deleted ||
        message.extras['viewOnce'] == true ||
        message.isHiddenFor(uid) ||
        clearedAt != null && message.createdAt?.isAfter(clearedAt) != true)
      continue;
    if (tab == SpaceMediaTab.links) {
      for (final uri in messageLinks(message)) {
        yield (message: message, uri: uri);
      }
    } else if (tab == SpaceMediaTab.shared) {
      final share = nchatShareOf(message);
      if (share == null) continue;
      final uri = shareUri(share);
      if (uri != null) yield (message: message, uri: uri);
    } else {
      final uri = safeMediaUri(message.mediaUrl);
      if (uri != null && _matches(message, tab))
        yield (message: message, uri: uri);
    }
  }
}

enum MediaSort { newest, oldest, name, size }

enum MediaPeriod { day, month, year }

DateTime? periodOf(ChatMessage message, MediaPeriod period) {
  final date = message.createdAt?.toLocal();
  if (date == null) return null;
  return DateTime(
    date.year,
    period == MediaPeriod.year ? 1 : date.month,
    period == MediaPeriod.day ? date.day : 1,
  );
}

int compareMediaTime(ChatMessage a, ChatMessage b) {
  final order = (a.createdAt?.microsecondsSinceEpoch ?? 0).compareTo(
    b.createdAt?.microsecondsSinceEpoch ?? 0,
  );
  return order == 0 ? a.id.compareTo(b.id) : order;
}

String attachmentSender(
  ChatMessage message,
  Map<String, Map<String, String>> profiles,
) {
  final name = profiles[message.senderId]?['nickname']?.trim();
  if (name != null && name.isNotEmpty) return name;
  final inline = message.extras['senderName']?.toString().trim();
  return inline == null || inline.isEmpty ? message.senderId : inline;
}

bool matchesMediaSearch(SpaceAttachment item, String keyword, String sender) {
  if (keyword.isEmpty) return true;
  final message = item.message;
  final share = nchatShareOf(message);
  return [
    message.text,
    mediaName(message),
    sender,
    item.uri.toString(),
    if (share != null) ...[share.title, share.subtitle, share.source],
  ].any((value) => value.toLowerCase().contains(keyword));
}
