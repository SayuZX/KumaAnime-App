import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/providers/music_http_client.dart';
import 'package:kumaanime/features/music/services/music_metadata_cache.dart';

class LyricsService {
  LyricsService({http.Client? client}) : _http = MusicHttpClient(client);

  final MusicHttpClient _http;
  late MusicMetadataCache _cache = MusicMetadataCache();

  void useMetadataCache(MusicMetadataCache cache) => _cache = cache;

  static const _timestamp = r'(\d{1,3}):([0-5]?\d)(?:[.:,](\d{1,3}))?';
  static final _lineTag = RegExp('\\[$_timestamp\\]\\s*');
  static final _wordTag = RegExp('<$_timestamp>');
  static final _offsetTag = RegExp(
    r'\[offset\s*:\s*([+-]?\d+)\s*\]',
    caseSensitive: false,
  );

  /// A positive file offset advances every cue. The listener's adjustment is
  /// applied separately by [LyricsData.activeLineIndex], never baked in here.
  static List<LyricsLine> parseLrc(String raw) {
    final offsetTag = _offsetTag.firstMatch(raw);
    final offset = offsetTag == null ? 0 : int.tryParse(offsetTag[1]!) ?? 0;
    final cues = <int, String>{};
    final starts = <int>[];
    var hasText = false;
    for (final line in LineSplitter.split(raw)) {
      final row = line.trimLeft();
      var tag = _lineTag.matchAsPrefix(row);
      if (tag == null) continue;
      starts.clear();
      var end = 0;
      while (tag != null) {
        final minutes = int.parse(tag[1]!);
        final seconds = int.parse(tag[2]!);
        final fraction = tag[3];
        final ms = fraction == null ? 0 : int.parse(fraction.padRight(3, '0'));
        final start = (minutes * 60 + seconds) * 1000 + ms - offset;
        starts.add(start < 0 ? 0 : start);
        end = tag.end;
        tag = _lineTag.matchAsPrefix(row, end);
      }
      final body = row.substring(end);
      final text = (body.contains('<') ? body.replaceAll(_wordTag, '') : body)
          .trim();
      if (text.isNotEmpty) hasText = true;
      for (final start in starts) {
        // Keep explicit pauses, but don't let one mask words at the same time.
        final previous = cues[start];
        if (previous == null || previous.isEmpty) {
          cues[start] = text;
        } else if (text.isNotEmpty && previous != text) {
          cues[start] = '$previous\n$text';
        }
      }
    }
    if (!hasText) return const [];
    return [
      for (final cue in cues.entries)
        LyricsLine(timeMs: cue.key, text: cue.value),
    ]..sort((a, b) => a.timeMs.compareTo(b.timeMs));
  }

  static String _cleanQueryPiece(String raw) {
    return raw
        .replaceAll(
          RegExp(
            r'\s*[\(\[](?:official\s*)?(?:music\s*video|video|mv|lyrics?|audio|hd|4k|live|ver\.?[^)\]]*)[\)\]]',
            caseSensitive: false,
          ),
          '',
        )
        .replaceAll(
          RegExp(r'\s+(?:ft\.?|feat\.?)\s+.*$', caseSensitive: false),
          '',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  Future<LyricsData?> fetchLyrics(
    MusicTrack track, {
    bool forceRefresh = false,
  }) async {
    final exactOnly = _cache.dataSaver && !forceRefresh;
    try {
      return await _cache.getOrLoad<LyricsData?>(
        'lyrics:${track.provider}:${track.id}',
        () async {
          final artist = _cleanQueryPiece(track.artist);
          var title = _cleanQueryPiece(track.title);
          if (title.toLowerCase().startsWith('${artist.toLowerCase()} - ')) {
            title = title.substring(artist.length + 3).trim();
          }
          if (title.isEmpty || (artist.isEmpty && !track.isNative)) return null;
          final params = {
            'track_name': title,
            if (artist.isNotEmpty) 'artist_name': artist,
          };
          final exact = artist.isEmpty
              ? null
              : await _get('/api/get', {
                  ...params,
                  if (track.seconds > 0 && track.seconds <= 3600)
                    'duration': '${track.seconds}',
                  if (track.albumTitle case final String album
                      when album.isNotEmpty)
                    'album_name': album,
                });
          if (exact is Map) {
            final lyrics = _fromLrcLibItem(track.id, exact);
            if (lyrics != null) return lyrics;
          }
          if (exactOnly) return null;
          await Future<void>.delayed(const Duration(milliseconds: 250));
          final matches = await _get('/api/search', params);
          if (matches is! List)
            throw const FormatException('Invalid LRCLIB result');
          LyricsData? best;
          var score = -1;
          for (final item in matches.whereType<Map>()) {
            if (artist.isEmpty &&
                item['trackName']?.toString().toLowerCase() !=
                    title.toLowerCase()) {
              continue;
            }
            final seconds = item['duration'];
            final diff = seconds is num && track.seconds > 0
                ? (seconds - track.seconds).abs()
                : 0;
            if (diff > 15) continue;
            final candidate = _fromLrcLibItem(track.id, item);
            if (candidate == null) continue;
            final rank = (candidate.isSynced ? 20 : 0) + (15 - diff.round());
            if (rank > score) {
              best = candidate;
              score = rank;
            }
          }
          return best;
        },
        ttl: const Duration(minutes: 15),
        refresh: forceRefresh,
        variesByDataSaver: false,
        shouldCache: (lyrics) => lyrics != null || !exactOnly,
      );
    } on TimeoutException {
      return null;
    } on http.ClientException {
      return null;
    } on IOException {
      return null;
    } on MusicRateLimitException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<Object?> _get(String path, Map<String, String> params) async {
    final response = await _http.get(
      Uri.https('lrclib.net', path, params),
      headers: const {
        'User-Agent':
            'NovaMusic/4.12 (https://github.com/SayuZX/KumaAnime-App)',
      },
      retryable: (res) =>
          const {408, 429, 500, 502, 503, 504}.contains(res.statusCode),
    );
    if (response.statusCode == 404) return null;
    if (response.statusCode != 200)
      throw http.ClientException('LRCLIB ${response.statusCode}');
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  LyricsData? _fromLrcLibItem(String trackId, Map<dynamic, dynamic> map) {
    final instrumental = map['instrumental'] == true;
    final syncedRaw = map['syncedLyrics'] is String
        ? (map['syncedLyrics'] as String).trim()
        : '';
    final plainRaw = map['plainLyrics'] is String
        ? (map['plainLyrics'] as String).trim()
        : '';
    final parsed = syncedRaw.isNotEmpty
        ? parseLrc(syncedRaw)
        : const <LyricsLine>[];
    if (!instrumental && parsed.isEmpty && plainRaw.isEmpty) return null;
    return LyricsData(
      trackId: trackId,
      source: 'LrcLib',
      syncedLines: parsed,
      plainLyrics: plainRaw.isNotEmpty
          ? plainRaw
          : parsed.map((e) => e.text).where((t) => t.isNotEmpty).join('\n'),
      instrumental: instrumental,
    );
  }

  void dispose() {
    _http.dispose();
    _cache.clear();
  }
}
