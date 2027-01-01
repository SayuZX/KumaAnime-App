import 'dart:convert';

import 'package:crypto/crypto.dart';

/// An Android document grant or a user-supplied permanent audio address. The
/// resolved CDN URL, response headers and temporary access tokens are not saved.
final class AudioSource {
  AudioSource._(this.uri, this.id);

  final Uri uri;
  final String id;
  bool get local => uri.scheme == 'content';
  String get provider => local ? 'device' : 'stream';

  static final _extension = RegExp(
    r'\.(mp3|m4a|flac|wav|ogg|oga|opus|aac|webm)$',
    caseSensitive: false,
  );
  static final _host = RegExp(
    r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$',
  );
  static const _external = [
    'youtube.com',
    'youtube-nocookie.com',
    'youtu.be',
    'googlevideo.com',
    'youtube.googleapis.com',
    'youtubei.googleapis.com',
    'ytimg.com',
  ];

  static AudioSource? parse(Uri? uri) {
    if (uri == null ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.authority.contains('@') ||
        uri.hasFragment ||
        uri.path.isEmpty ||
        uri.toString().length > 4096) {
      return null;
    }
    if (uri.scheme == 'https') {
      final host = uri.host;
      if (uri.port != 443 ||
          uri.hasQuery ||
          !_host.hasMatch(host) ||
          _external.any(
            (domain) => host == domain || host.endsWith('.$domain'),
          ) ||
          !_extension.hasMatch(uri.path)) {
        return null;
      }
    } else if (uri.scheme != 'content' || uri.hasPort) {
      return null;
    }
    final digest = sha256.convert(utf8.encode(uri.toString()));
    return AudioSource._(uri, 'audio_$digest');
  }

  String artwork(String path) {
    if (!local || path.isEmpty || path.length > 2048) return '';
    final value = Uri.tryParse(path);
    if (value == null ||
        value.scheme != 'file' ||
        value.authority.isNotEmpty ||
        value.hasQuery ||
        value.hasFragment ||
        !value.path.endsWith('/cache/nova_music_art/${id.substring(6)}.jpg')) {
      return '';
    }
    return value.toString();
  }
}
