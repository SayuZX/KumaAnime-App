import 'package:flutter/services.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/playback.dart';

/// Only the document picker can import a content URI. Never promote a catalog
/// link, historic provider ID, or untrusted search result to native playback.
final class PlaybackProvider {
  const PlaybackProvider(this._bridge);

  final MusicPlayback _bridge;
  static const _channel = MethodChannel('app.kumaanime/music');

  Future<List<MusicTrack>> pickAudio() async {
    final rows = await _channel.invokeListMethod<Object?>('pickAudio');
    if (rows == null || rows.isEmpty) return const [];
    final tracks = <String, MusicTrack>{};
    for (final row in rows.whereType<Map>()) {
      final uri = Uri.tryParse(row['uri'] as String? ?? '');
      if (uri == null || !uri.isScheme('content')) continue;
      final track = MusicTrack.audio(
        uri: uri,
        title: row['title'] as String,
        artist: row['artist'] as String? ?? '',
        art: row['art'] as String? ?? '',
        albumTitle: row['album'] as String?,
        seconds: row['seconds'] as int? ?? 0,
      );
      tracks[track.id] = track;
    }
    return tracks.values.toList(growable: false);
  }

  Future<void> releaseAudio(Uri uri) =>
      _channel.invokeMethod<void>('releaseAudio', {'uri': uri.toString()});

  Future<MusicTransport?> connect(int request, MusicTrack track) async {
    final uri = track.audioUri;
    if (uri == null) {
      if (!track.isYouTube) return null;
      return _bridge.connect(request, track.id);
    }
    await _bridge.send('connectAudio', {
      'request': request,
      'uri': uri.toString(),
    });
    return NativeAudioTransport(_bridge, request);
  }
}
