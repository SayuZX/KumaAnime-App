import 'dart:io';

import 'package:kumaanime/core/messages/messageModels.dart';
import 'package:kumaanime/core/messages/nchatModels.dart';
import 'package:kumaanime/features/nchat/media/reference.dart';

import 'usage.dart';

const mib = 1024 * 1024;

enum CacheCategory {
  images,
  videos,
  audio,
  voice,
  documents,
  stickers,
  thumbnails,
  temporary,
  wallpapers,
  database;

  bool get removable => this != wallpapers && this != database;
}

CacheCategory mediaCategory(ChatMessage message) => switch (message.type) {
  MessageType.gif || MessageType.sticker => CacheCategory.stickers,
  MessageType.image =>
    mediaExtension(message) == 'gif'
        ? CacheCategory.stickers
        : CacheCategory.images,
  MessageType.video => CacheCategory.videos,
  MessageType.audio || MessageType.file
      when nchatSubtypeOf(message) == NChatSubtype.voice =>
    CacheCategory.voice,
  MessageType.audio =>
    nchatFileNameOf(message).isEmpty &&
            (message.extras['waveform'] is List || nchatDurationOf(message) > 0)
        ? CacheCategory.voice
        : CacheCategory.audio,
  MessageType.file when nchatSubtypeOf(message) == NChatSubtype.video =>
    CacheCategory.videos,
  MessageType.file => attachmentCategory(mediaExtension(message)),
  _ => CacheCategory.documents,
};

/// Attachments sent through the file picker may be media even if the CDN URL
/// is opaque. Use the same classification when reading older document indexes.
CacheCategory attachmentCategory(String extension) => switch (extension) {
  'gif' => CacheCategory.stickers,
  'jpg' ||
  'jpeg' ||
  'png' ||
  'webp' ||
  'avif' ||
  'heic' ||
  'heif' => CacheCategory.images,
  'mp4' ||
  'mov' ||
  'mkv' ||
  'webm' ||
  'avi' ||
  '3gp' ||
  'm4v' => CacheCategory.videos,
  'mp3' ||
  'm4a' ||
  'aac' ||
  'opus' ||
  'ogg' ||
  'wav' ||
  'flac' => CacheCategory.audio,
  _ => CacheCategory.documents,
};

String mediaExtension(ChatMessage message) {
  final segments = Uri.tryParse(message.mediaUrl)?.pathSegments;
  for (final candidate in [
    nchatFileNameOf(message),
    if (segments != null && segments.isNotEmpty) segments.last,
  ]) {
    final match = RegExp(r'\.([a-z0-9]{1,8})$')
        .firstMatch(candidate.toLowerCase());
    if (match != null) return match.group(1)!;
  }
  return switch (message.type) {
    MessageType.gif => 'gif',
    MessageType.sticker => 'webp',
    MessageType.image => 'jpg',
    MessageType.audio => 'm4a',
    MessageType.video => 'mp4',
    _ => 'bin',
  };
}

bool autoDownloadAllowed(
  NChatNetwork network, {
  required bool wifi,
  required bool mobile,
  required bool roaming,
  required bool saver,
  required bool lowBandwidth,
  required bool thumbnail,
}) {
  if (lowBandwidth && !thumbnail) return false;
  if (saver && network != NChatNetwork.wifi) return false;
  return switch (network) {
    NChatNetwork.wifi => wifi,
    NChatNetwork.mobile => mobile,
    NChatNetwork.roaming => roaming,
    // NWPath can identify cellular, but not whether a SIM is roaming.
    NChatNetwork.cellular => mobile && roaming,
    NChatNetwork.unknown => false,
  };
}

Uri? mediaUri(String value) {
  if (value.length > 8192 || RegExp(r'[\s\\\x00-\x1f\x7f]').hasMatch(value))
    return null;
  final uri = Uri.tryParse(value);
  if (uri == null ||
      uri.scheme != 'https' ||
      !uri.hasAuthority ||
      uri.userInfo.isNotEmpty ||
      uri.authority.contains('@') ||
      uri.port != 443 ||
      uri.host.isEmpty ||
      uri.host == 'media.nchat.invalid' ||
      !uri.host.contains('.') ||
      uri.host.endsWith('.local') ||
      uri.host.endsWith('.localhost') ||
      !RegExp(r'^[a-z0-9.-]+$').hasMatch(uri.host))
    return null;
  final ip = InternetAddress.tryParse(uri.host);
  return ip == null || publicAddress(ip) ? uri : null;
}

bool publicAddress(InternetAddress ip) {
  if (ip.isLoopback || ip.isLinkLocal || ip.isMulticast) return false;
  final b = ip.rawAddress;
  if (b.length == 16) return b[0] & 0xe0 == 0x20;
  return b[0] != 0 &&
      b[0] != 10 &&
      b[0] < 224 &&
      !(b[0] == 172 && b[1] >= 16 && b[1] <= 31) &&
      !(b[0] == 192 && b[1] == 168) &&
      !(b[0] == 100 && b[1] >= 64 && b[1] <= 127) &&
      !(b[0] == 198 && (b[1] == 18 || b[1] == 19));
}

/// A custom HttpClient connection factory replaces its default TLS connection.
/// Pin the validated address, but use the original host for certificate and SNI.
Future<ConnectionTask<Socket>> connectPublicMedia(
  Uri uri,
  String? proxy,
  int? port,
) async {
  if (proxy != null || mediaUri(uri.toString()) == null) {
    throw const SocketException('Unavailable media host');
  }
  final addresses = await InternetAddress.lookup(uri.host)
      .timeout(const Duration(seconds: 10));
  if (addresses.isEmpty || !addresses.every(publicAddress)) {
    throw const SocketException('Unavailable media host');
  }
  final task = await Socket.startConnect(addresses.first, uri.port);
  final secure = task.socket.then<Socket>(
    (raw) => SecureSocket.secure(raw, host: uri.host),
  );
  return ConnectionTask.fromSocket(secure, task.cancel);
}

Uri? thumbnailUri(ChatMessage message, int width) {
  if (message.extras['viewOnce'] == true || mediaIdOf(message.mediaUrl) != null) {
    return null;
  }
  final explicit = message.extras['thumbnailUrl'];
  if (explicit is String && explicit.isNotEmpty) return mediaUri(explicit);
  final uri = mediaUri(message.mediaUrl);
  if (uri == null || uri.hasQuery || uri.hasFragment) return null;
  final video = message.type == MessageType.video;
  final segments = uri.pathSegments;
  if (uri.host == 'ucarecdn.com' &&
      segments.isNotEmpty &&
      RegExp(r'^[a-fA-F0-9]{8}-(?:[a-fA-F0-9]{4}-){3}[a-fA-F0-9]{12}$')
          .hasMatch(segments.first) &&
      segments.skip(1).every((part) => part.isEmpty)) {
    return uri.replace(
      path:
          '/${segments.first}/${video ? '-/videoframe/0/' : ''}-/resize/${width}x/',
    );
  }
  if (uri.host == 'res.cloudinary.com' &&
      segments.length >= 4 &&
      segments[1] == (video ? 'video' : 'image') &&
      segments[2] == 'upload' &&
      !segments[3].startsWith('s--')) {
    final path = segments.toList()
      ..insert(3, video ? 'w_$width,so_0' : 'w_$width');
    if (video)
      path.last = '${path.last.replaceFirst(RegExp(r'\.[^./]+$'), '')}.jpg';
    return uri.replace(pathSegments: path);
  }
  return null;
}
