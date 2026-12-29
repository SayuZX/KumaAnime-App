import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:kumaanime/core/music/providers/music_http_client.dart';
import 'package:kumaanime/features/music/services/music_metadata_cache.dart';

typedef MusicRequestMetadata = ({
  int? releaseYear,
  String? genre,
  String? description,
});

class MusicTrack {
  const MusicTrack._(
    this.id,
    this.title,
    this.artist,
    this.art,
    this.path,
    this.seconds, {
    this.provider = 'audius',
    this.artistId,
    this.albumId,
    this.albumTitle,
    this.explicit = false,
    this.isVideo = false,
  });

  final String id;
  final String title;
  final String artist;
  final String art;
  final String path;
  final int seconds;
  final String provider;
  final String? artistId;
  final String? albumId;
  final String? albumTitle;
  final bool explicit;
  final bool isVideo;

  static final _audiusId = RegExp(r'^[a-zA-Z0-9]{1,64}$');
  static final _youtubeId = RegExp(r'^[a-zA-Z0-9_-]{11}$');
  static final _controls = RegExp(r'[\x00-\x1F\x7F-\x9F]');

  bool get isYouTube => provider == 'youtube';

  bool get isAudius => provider == 'audius';

  String get url => isYouTube
      ? source.toString()
      : 'https://api.audius.co/v1/tracks/$id/stream?app_name=Nova';

  Uri get source => isYouTube
      ? Uri.https('www.youtube.com', '/watch', {'v': id})
      : Uri.https('audius.co', path);

  static String _sanitizeArt(dynamic raw) {
    final art = Uri.tryParse(raw?.toString() ?? '');
    if (art != null &&
        art.isScheme('https') &&
        art.host.isNotEmpty &&
        art.userInfo.isEmpty &&
        art.toString().length <= 2048) {
      return art.toString();
    }
    return '';
  }

  static MusicTrack? youtube({
    required String videoId,
    required String title,
    required String artist,
    String art = '',
    int seconds = 0,
    String? artistId,
    String? albumId,
    String? albumTitle,
    bool explicit = false,
    bool isVideo = false,
  }) {
    final cleanId = videoId.trim();
    final cleanTitle = title.replaceAll(_controls, ' ').trim();
    final cleanArtist = artist.replaceAll(_controls, ' ').trim();
    if (!_youtubeId.hasMatch(cleanId) ||
        cleanTitle.isEmpty ||
        cleanTitle.length > 512) {
      return null;
    }
    final sanitizedArt = _sanitizeArt(art);
    final resolvedArt = sanitizedArt.isNotEmpty
        ? sanitizedArt
        : 'https://i.ytimg.com/vi/$cleanId/hqdefault.jpg';

    return MusicTrack._(
      cleanId,
      cleanTitle,
      cleanArtist.isEmpty ? 'YouTube Music' : cleanArtist,
      resolvedArt,
      '/watch?v=$cleanId',
      seconds > 0 ? seconds : 0,
      provider: 'youtube',
      artistId: artistId?.trim().isEmpty == true ? null : artistId?.trim(),
      albumId: albumId?.trim().isEmpty == true ? null : albumId?.trim(),
      albumTitle: albumTitle?.trim().isEmpty == true
          ? null
          : albumTitle?.trim(),
      explicit: explicit,
      isVideo: isVideo,
    );
  }

  static MusicTrack? fromApi(Map data, {bool dataSaver = false}) {
    final access = data['access'];
    if (data['is_streamable'] != true ||
        data['is_stream_gated'] != false ||
        access is! Map ||
        access['stream'] != true ||
        data['is_delete'] == true ||
        data['is_unlisted'] == true ||
        data['stream_conditions'] != null)
      return null;
    final art = data['artwork'];
    final user = data['user'];
    return fromStorage({
      'id': data['id'],
      'title': data['title'],
      'artist': user is Map ? user['name'] : null,
      if (art is Map)
        'art': dataSaver
            ? art['150x150'] ?? art['480x480']
            : art['480x480'] ?? art['150x150'],
      'path': data['permalink'],
      'seconds': data['duration'],
      'provider': 'audius',
    });
  }

  static MusicTrack? fromStorage(Map data) {
    final provider = (data['provider'] ?? 'audius').toString();
    if (provider == 'youtube') {
      final id = data['id'];
      final title = data['title'];
      final artist = data['artist'];
      if (id is! String || title is! String || artist is! String) return null;
      return youtube(
        videoId: id,
        title: title,
        artist: artist,
        art: data['art']?.toString() ?? '',
        seconds: data['seconds'] is num ? (data['seconds'] as num).toInt() : 0,
        artistId: data['artistId']?.toString(),
        albumId: data['albumId']?.toString(),
        albumTitle: data['albumTitle']?.toString(),
        explicit: data['explicit'] == true,
        isVideo: data['isVideo'] == true,
      );
    }

    if (provider != 'audius') return null;
    final id = data['id'], title = data['title'], artist = data['artist'];
    final path = data['path'], seconds = data['seconds'];
    if (id is! String ||
        !_audiusId.hasMatch(id) ||
        title is! String ||
        title.trim().isEmpty ||
        title.length > 512 ||
        artist is! String ||
        artist.trim().isEmpty ||
        artist.length > 512 ||
        path is! String ||
        !path.startsWith('/') ||
        seconds is! num ||
        seconds <= 0)
      return null;
    return MusicTrack._(
      id,
      title.replaceAll(_controls, ' ').trim(),
      artist.replaceAll(_controls, ' ').trim(),
      _sanitizeArt(data['art']),
      path,
      seconds.toInt(),
      provider: 'audius',
    );
  }

  Map<String, String> get media => {
    'id': id,
    'title': title,
    'artist': artist,
    'art': art,
    if (isAudius) 'url': url,
    'provider': provider,
  };

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title,
    'artist': artist,
    'art': art,
    'path': path,
    'seconds': seconds,
    'provider': provider,
    if (artistId != null) 'artistId': artistId,
    if (albumId != null) 'albumId': albumId,
    if (albumTitle != null) 'albumTitle': albumTitle,
    if (explicit) 'explicit': true,
    if (isVideo) 'isVideo': true,
  };
}

class MusicCatalog {
  MusicCatalog({http.Client? client})
    : _hasCustomClient = client != null,
      _client = MusicHttpClient(client);

  final bool _hasCustomClient;
  final MusicHttpClient _client;
  final metadataCache = MusicMetadataCache();

  bool get usesInjectedClient => _hasCustomClient;

  Future<List<MusicTrack>> load(String query, {bool refresh = false}) {
    final key = query.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
    return metadataCache.getOrLoad(
      'audius:$key',
      () => _fetch(key),
      refresh: refresh,
    );
  }

  Future<List<MusicTrack>> _fetch(String key) async {
    final saving = metadataCache.dataSaver;
    final uri = Uri.https(
      'api.audius.co',
      '/v1/tracks/${key.isEmpty ? 'trending' : 'search'}',
      {
        'app_name': 'Nova',
        'limit': saving ? '12' : '30',
        if (key.isNotEmpty) 'query': key,
      },
    );
    return _tracks(await _data(uri), saving);
  }

  Future<List<MusicTrack>> related(MusicTrack seed) async {
    if (!seed.isAudius) throw ArgumentError('Expected an Audius track');
    final saving = metadataCache.dataSaver;
    final items = await _data(
      Uri.https('api.audius.co', '/v1/tracks/${seed.id}/related', {
        'app_name': 'Nova',
        'limit': saving ? '12' : '30',
      }),
    );
    return _tracks(
      items,
      saving,
    ).where((t) => t.id != seed.id).toList(growable: false);
  }

  Future<MusicRequestMetadata> requestMetadata(MusicTrack track) async {
    if (!track.isAudius) throw ArgumentError('Expected an Audius track');
    final row = await _fetchData(
      Uri.https('api.audius.co', '/v1/tracks/${track.id}', {'app_name': 'Nova'}),
    );
    if (row is! Map || MusicTrack.fromApi(row)?.id != track.id) {
      throw const FormatException('Audius track unavailable');
    }
    String? optional(String key) {
      final value = row[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }
    return (
      releaseYear: DateTime.tryParse(optional('release_date') ?? '')?.year,
      genre: optional('genre'),
      description: optional('description'),
    );
  }

  Future<Object?> _fetchData(Uri uri) async {
    final response = await _client.get(
      uri,
      headers: const {'Accept': 'application/json'},
      retryable: (response) =>
          const {408, 429, 500, 502, 503, 504}.contains(response.statusCode),
    );
    if (response.statusCode != 200) {
      throw http.ClientException('Audius ${response.statusCode}', uri);
    }
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    return body is Map ? body['data'] : null;
  }

  Future<List> _data(Uri uri) async {
    final data = await _fetchData(uri);
    if (data is! List) throw const FormatException('Invalid Audius response');
    return data;
  }

  List<MusicTrack> _tracks(List data, bool saving) {
    final ids = <String>{};
    return data
        .whereType<Map>()
        .map((item) => MusicTrack.fromApi(item, dataSaver: saving))
        .whereType<MusicTrack>()
        .where((track) => ids.add(track.id))
        .toList(growable: false);
  }

  Future<List<({String id, String name, String author, String artwork})>>
  publicPlaylists({bool refresh = false}) => metadataCache.getOrLoad(
    'audius:playlists:anime',
    () async {
      final saving = metadataCache.dataSaver;
      final data = await _data(
        Uri.https('api.audius.co', '/v1/playlists/search', {
          'app_name': 'Nova',
          'query': 'anime',
          'limit': saving ? '6' : '15',
        }),
      );
      final seen = <String>{};
      final results =
          <({String id, String name, String author, String artwork})>[];
      for (final row in data.whereType<Map>()) {
        final id = row['id'];
        final name = row['playlist_name'];
        final artist = row['user'];
        final art = row['artwork'];
        final access = row['access'];
        if (id is! String ||
            !MusicTrack._audiusId.hasMatch(id) ||
            name is! String ||
            name.trim().isEmpty ||
            row['is_private'] != false ||
            row['is_stream_gated'] != false ||
            row['is_delete'] == true ||
            row['is_unlisted'] == true ||
            row['track_count'] == 0 ||
            access is! Map ||
            access['stream'] != true ||
            !seen.add(id))
          continue;
        results.add((
          id: id,
          name: name.trim(),
          author: artist is Map
              ? artist['name']?.toString() ?? 'Audius'
              : 'Audius',
          artwork: MusicTrack._sanitizeArt(
            art is Map
                ? art[saving ? '150x150' : '480x480'] ?? art['150x150']
                : null,
          ),
        ));
      }
      return results;
    },
    ttl: const Duration(minutes: 30),
    refresh: refresh,
  );

  Future<List<MusicTrack>> playlistTracks(String id) {
    if (!MusicTrack._audiusId.hasMatch(id)) return Future.value(const []);
    return metadataCache.getOrLoad('audius:playlist:$id', () async {
      final data = await _data(
        Uri.https('api.audius.co', '/v1/playlists/$id/tracks', {
          'app_name': 'Nova',
        }),
      );
      return _tracks(data, metadataCache.dataSaver);
    });
  }

  void dispose() {
    _client.dispose();
    metadataCache.clear();
  }
}
