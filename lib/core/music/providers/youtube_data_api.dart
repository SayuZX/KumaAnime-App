import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:html/parser.dart' show parseFragment;
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/music_configuration.dart';
import 'package:kumaanime/core/music/playback.dart';
import 'package:kumaanime/core/music/providers/music_http_client.dart';
import 'package:kumaanime/features/music/services/music_metadata_cache.dart';
import 'package:package_info_plus/package_info_plus.dart';

enum YouTubeApiErrorKind {
  notConfigured,
  invalidKey,
  identityUnavailable,
  restricted,
  accessDenied,
  authenticationRequired,
  regionalRestriction,
  apiDisabled,
  quotaExceeded,
  rateLimited,
  notFound,
  invalidRequest,
  unavailable,
  timeout,
  network,
  invalidResponse,
}

/// Do not expose request headers, queries, or Google's error message to logs.
class YouTubeApiException implements Exception {
  const YouTubeApiException(this.kind, {this.statusCode});

  final YouTubeApiErrorKind kind;
  final int? statusCode;

  bool get blocksDiscovery => switch (kind) {
    YouTubeApiErrorKind.notConfigured ||
    YouTubeApiErrorKind.invalidKey ||
    YouTubeApiErrorKind.identityUnavailable ||
    YouTubeApiErrorKind.restricted ||
    YouTubeApiErrorKind.apiDisabled ||
    YouTubeApiErrorKind.quotaExceeded ||
    YouTubeApiErrorKind.rateLimited => true,
    _ => false,
  };

  @override
  String toString() => 'YouTube Data API: ${kind.name} ($statusCode)';
}

typedef _Json = Map<String, dynamic>;
typedef _Page = ({List<_Json> items, String next});
typedef _Features = ({List<String> channels, String? playlist});

/// YouTube resets its search and general read buckets at Pacific midnight.
/// At midnight DST starts *after* the second Sunday in March and ends *after*
/// the first Sunday in November. Work in UTC regardless of the device zone.
DateTime _nextQuotaReset(DateTime instant) {
  final now = instant.toUtc();
  var date = DateTime.utc(now.year, now.month, now.day);
  while (true) {
    final march = DateTime.utc(date.year, 3, 8);
    final november = DateTime.utc(date.year, 11);
    final start = march.add(Duration(days: 7 - march.weekday));
    final end = november.add(Duration(days: 7 - november.weekday));
    final summer = date.isAfter(start) && !date.isAfter(end);
    final reset = date.add(Duration(hours: summer ? 7 : 8));
    if (reset.isAfter(now)) return reset;
    date = date.add(const Duration(days: 1));
  }
}

/// Official Data API metadata only. Playback belongs to the YouTube player.
class YouTubeDataApiClient {
  YouTubeDataApiClient({
    http.Client? client,
    String? apiKey,
    DateTime Function()? now,
  }) : _http = MusicHttpClient(client),
       _now = now ?? DateTime.now,
       _explicitApiKey = apiKey?.trim();

  final MusicHttpClient _http;
  final String? _explicitApiKey;
  late MusicMetadataCache _cache = MusicMetadataCache();
  final DateTime Function() _now;
  late DateTime _reset = _nextQuotaReset(_now());
  int _searches = 0;
  int _reads = 0;
  YouTubeApiException? _searchLimit;
  YouTubeApiException? _readLimit;
  Map<String, String>? _headers;

  void _rollQuotaWindow() {
    final now = _now();
    if (now.isBefore(_reset)) return;
    _reset = _nextQuotaReset(now);
    _searches = _reads = 0;
    _searchLimit = _readLimit = null;
  }

  /// Dispatches by this instance, including retries, not project-wide usage.
  /// Only an explicit server quota error blocks a bucket. Clearing metadata
  /// cannot spend another request against an exhausted daily quota.
  ({
    int searches,
    int reads,
    bool searchBlocked,
    bool readBlocked,
    DateTime resetsAt,
  })
  get quota {
    _rollQuotaWindow();
    return (
      searches: _searches,
      reads: _reads,
      searchBlocked: _searchLimit != null,
      readBlocked: _readLimit != null,
      resetsAt: _reset,
    );
  }

  void useMetadataCache(MusicMetadataCache cache) => _cache = cache;

  // A Firebase app key does not grant access to YouTube Data API v3.
  bool get isConfigured =>
      (_explicitApiKey ?? MusicConfiguration.currentKey).isNotEmpty;

  Future<String> _resolveKey() async =>
      _explicitApiKey ?? await MusicConfiguration.resolveKey();

  Future<bool> configured() async => (await _resolveKey()).isNotEmpty;

  static Future<Map<String, String>> _applicationHeaders() async {
    if (!Platform.isAndroid && !Platform.isIOS) return const {};
    final name = (await PackageInfo.fromPlatform()).packageName.trim();
    const missing = YouTubeApiException(
      YouTubeApiErrorKind.identityUnavailable,
    );
    if (name.isEmpty) throw missing;
    if (Platform.isIOS) return {'X-Ios-Bundle-Identifier': name};
    // Play App Signing can replace the upload certificate. Only the installed
    // package's signer identifies this build, not a build-time fingerprint.
    final signer = await AndroidMusicPlayback.signingCertificateSha1();
    final cert = signer?.replaceAll(':', '').trim().toUpperCase() ?? '';
    if (!RegExp(r'^[0-9A-F]{40}$').hasMatch(cert)) throw missing;
    return {'X-Android-Package': name, 'X-Android-Cert': cert};
  }

  static final _duration = RegExp(
    r'^P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)(?:\.\d+)?S)?)?$',
  );
  static final _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final _keyFormat = RegExp(r'^[A-Za-z0-9_-]+$');
  static final _resourceId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');
  static final _topic = RegExp(r'\s*-\s*Topic$', caseSensitive: false);
  static final _vevo = RegExp(r'VEVO$', caseSensitive: false);
  static final _officialRelease = RegExp(
    r'\bofficial (?:music video|audio|video|visualizer|lyric[s]? video)\b',
    caseSensitive: false,
  );
  static final _tokenFormat = RegExp(r'^[a-zA-Z0-9._~+/-]+=*$');
  static final _album = RegExp(r'\balbum\b|アルバム|앨범', caseSensitive: false);
  static final _single = RegExp(
    r'\b(?:single|ep)\s*(?:$|\]|\))|シングル|싱글',
    caseSensitive: false,
  );
  static final _video = RegExp(
    r'\b(?:music video|official video|[mp]v|m/v|video clip|video klip|'
    r'video musik|lyric[s]? video|video lirik|official visualizer)\b|'
    r'ミュージックビデオ|뮤직비디오',
    caseSensitive: false,
  );
  static final _explicit = RegExp(
    r'(?:\[|\()\s*explicit(?: content| version| lyrics)?\s*(?:\]|\))',
    caseSensitive: false,
  );

  static int parseIsoDurationSeconds(String iso) {
    final match = _duration.firstMatch(iso);
    if (match == null) return 0;
    int part(int index) => int.tryParse(match[index] ?? '') ?? 0;
    return part(1) * 86400 + part(2) * 3600 + part(3) * 60 + part(4);
  }

  static String _text(Object? value) => value is String ? value.trim() : '';
  static _Json _map(Object? value) => value is _Json ? value : const {};

  // search.list escapes entities, unlike most resource list endpoints.
  static String _label(Object? value) {
    final text = _text(value);
    if (!text.contains('&')) return text;
    return parseFragment(text.replaceAll('<', '&lt;')).text?.trim() ?? '';
  }

  static String _artist(Object? value) =>
      _label(value).replaceFirst(_topic, '').trim();

  String _thumbnail(_Json snippet, {String? videoId}) {
    final thumbs = _map(snippet['thumbnails']);
    final sizes = _cache.dataSaver
        ? const ['medium', 'default', 'high']
        : const ['maxres', 'standard', 'high', 'medium', 'default'];
    for (final size in sizes) {
      final url = _text(_map(thumbs[size])['url']);
      if (url.isEmpty || url.length > 2048) continue;
      final uri = Uri.tryParse(url);
      if (uri != null &&
          uri.isScheme('https') &&
          uri.host.isNotEmpty &&
          uri.userInfo.isEmpty) {
        return url;
      }
    }
    if (_cache.dataSaver && videoId != null) {
      return 'https://i.ytimg.com/vi/$videoId/mqdefault.jpg';
    }
    return '';
  }

  static YouTubeApiErrorKind _failure(
    http.Response response, {
    required bool authorized,
  }) {
    final reasons = <String>{};
    try {
      final body = _map(jsonDecode(utf8.decode(response.bodyBytes)));
      final error = _map(body['error']);
      reasons.add(_text(error['status']));
      for (final list in [error['details'], error['errors']]) {
        if (list is! List) continue;
        for (final entry in list.whereType<_Json>()) {
          reasons.add(_text(entry['reason']));
        }
      }
    } on FormatException {
      // Proxies and service outages may return text or HTML, not JSON.
    }
    if (reasons.any(
      const {
        'quotaExceeded',
        'dailyLimitExceeded',
        'dailyLimitExceededUnreg',
        'QUOTA_EXCEEDED',
      }.contains,
    )) {
      return YouTubeApiErrorKind.quotaExceeded;
    }
    if (reasons.any(
      const {
        'API_KEY_INVALID',
        'API_KEY_EXPIRED',
        'keyInvalid',
        'keyExpired',
      }.contains,
    )) {
      return YouTubeApiErrorKind.invalidKey;
    }
    if (reasons.any(
      const {
        'videoChartNotFound',
        'videoNotFound',
        'playlistForbidden',
        'playlistItemsNotAccessible',
        'playlistNotFound',
        'channelNotFound',
        'channelSectionNotFound',
      }.contains,
    )) {
      return YouTubeApiErrorKind.notFound;
    }
    if (reasons.any(
      const {
        'UNAUTHENTICATED',
        'ACCESS_TOKEN_EXPIRED',
        'ACCESS_TOKEN_SCOPE_INSUFFICIENT',
        'authError',
        'authorizationRequired',
        'expired',
        'insufficientPermissions',
        'youtubeSignupRequired',
        'required',
      }.contains,
    )) {
      return YouTubeApiErrorKind.authenticationRequired;
    }
    if (reasons.contains('SERVICE_DISABLED') ||
        reasons.contains('accessNotConfigured')) {
      return YouTubeApiErrorKind.apiDisabled;
    }
    if (reasons.any(
      (r) =>
          r == 'ipRefererBlocked' ||
          (r.startsWith('API_KEY_') && r.endsWith('_BLOCKED')),
    )) {
      return YouTubeApiErrorKind.restricted;
    }
    if (reasons.any(
      const {
        'rateLimitExceeded',
        'userRateLimitExceeded',
        'RATE_LIMIT_EXCEEDED',
        'RESOURCE_EXHAUSTED',
      }.contains,
    )) {
      return YouTubeApiErrorKind.rateLimited;
    }
    return switch (response.statusCode) {
      401 =>
        authorized
            ? YouTubeApiErrorKind.authenticationRequired
            : YouTubeApiErrorKind.invalidKey,
      403 => YouTubeApiErrorKind.accessDenied,
      404 => YouTubeApiErrorKind.notFound,
      408 || 504 => YouTubeApiErrorKind.timeout,
      429 => YouTubeApiErrorKind.rateLimited,
      500 || 502 || 503 => YouTubeApiErrorKind.unavailable,
      _ => YouTubeApiErrorKind.invalidRequest,
    };
  }

  Future<_Page> _request(
    String endpoint,
    Map<String, String> params, {
    String? accessToken,
  }) async {
    final String credential;
    if (accessToken != null) {
      if (!_tokenFormat.hasMatch(accessToken)) {
        throw const YouTubeApiException(
          YouTubeApiErrorKind.authenticationRequired,
        );
      }
      credential = 'Bearer $accessToken';
    } else {
      credential = await _resolveKey();
      if (credential.isEmpty) {
        throw const YouTubeApiException(YouTubeApiErrorKind.notConfigured);
      }
      if (!_keyFormat.hasMatch(credential)) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidKey);
      }
    }
    final search = endpoint == 'search';
    _rollQuotaWindow();
    final exhausted = search ? _searchLimit : _readLimit;
    if (exhausted != null) throw exhausted;
    final fields = params['fields'];
    if (_cache.dataSaver && fields != null && fields.contains('thumbnails')) {
      params['fields'] = fields.replaceAll(
        'thumbnails',
        'thumbnails(medium/url,default/url)',
      );
    }
    final uri = Uri.https(
      'youtube.googleapis.com',
      '/youtube/v3/$endpoint',
      params,
    );
    try {
      late YouTubeApiErrorKind failure;
      final response = await _http.get(
        uri,
        headers: {
          if (accessToken == null)
            'X-Goog-Api-Key': credential
          else
            'Authorization': credential,
          ...(_headers ??= await _applicationHeaders()),
        },
        followRedirects: false,
        abortTrigger: _cache.abortTrigger,
        onAttempt: () {
          _rollQuotaWindow();
          final blocked = search ? _searchLimit : _readLimit;
          if (blocked != null) throw blocked;
          if (search) {
            _searches++;
          } else {
            _reads++;
          }
        },
        retryable: (res) {
          if (res.statusCode == 200) return false;
          failure = _failure(res, authorized: accessToken != null);
          return failure == YouTubeApiErrorKind.rateLimited ||
              failure == YouTubeApiErrorKind.timeout ||
              failure == YouTubeApiErrorKind.unavailable;
        },
      );
      if (response.statusCode != 200) {
        final error = YouTubeApiException(
          failure,
          statusCode: response.statusCode,
        );
        if (failure == YouTubeApiErrorKind.quotaExceeded) {
          if (search) {
            _searchLimit = error;
          } else {
            _readLimit = error;
          }
        }
        throw error;
      }
      final json = _map(jsonDecode(utf8.decode(response.bodyBytes)));
      final items = json['items'];
      if (items is! List ||
          (json['nextPageToken'] != null && json['nextPageToken'] is! String)) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
      }
      final records = items.whereType<_Json>().toList(growable: false);
      if (items.isNotEmpty && records.isEmpty) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
      }
      return (items: records, next: _text(json['nextPageToken']));
    } on PlatformException {
      throw const YouTubeApiException(YouTubeApiErrorKind.identityUnavailable);
    } on MissingPluginException {
      throw const YouTubeApiException(YouTubeApiErrorKind.identityUnavailable);
    } on TimeoutException {
      throw const YouTubeApiException(YouTubeApiErrorKind.timeout);
    } on MusicRateLimitException {
      throw const YouTubeApiException(YouTubeApiErrorKind.rateLimited);
    } on http.RequestAbortedException {
      throw http.RequestAbortedException();
    } on http.ClientException {
      throw const YouTubeApiException(YouTubeApiErrorKind.network);
    } on IOException {
      throw const YouTubeApiException(YouTubeApiErrorKind.network);
    } on FormatException {
      throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
    }
  }

  static const _videoParams = {
    'part': 'snippet,contentDetails,status',
    'fields': 'items(id,snippet(title,channelTitle,channelId,categoryId,liveBroadcastContent,thumbnails,description,publishedAt,defaultAudioLanguage,defaultLanguage),contentDetails(duration,licensedContent,regionRestriction,contentRating/ytRating),status(privacyStatus,uploadStatus,embeddable,madeForKids))',
  };

  Map<String, MusicTrack> _parseVideos(
    List<_Json> items, {
    required String region,
    ({String id, String title})? album,
    bool onlyPublic = false,
    String? linkedVideo,
  }) {
    final tracks = <String, MusicTrack>{};
    for (final item in items) {
      final id = _text(item['id']);
      if (!_videoId.hasMatch(id) || tracks.containsKey(id)) continue;
      final snippet = _map(item['snippet']);
      final details = _map(item['contentDetails']);
      final status = _map(item['status']);
      final restriction = _map(details['regionRestriction']);
      if (snippet['categoryId'] != '10') continue;
      if (snippet['liveBroadcastContent'] == 'live' ||
          snippet['liveBroadcastContent'] == 'upcoming')
        continue;
      if (status['privacyStatus'] == 'private' || status['embeddable'] == false)
        continue;
      if (onlyPublic &&
          (status['privacyStatus'] != 'public' || status['embeddable'] != true))
        continue;
      if (status['uploadStatus'] != null &&
          status['uploadStatus'] != 'processed')
        continue;
      if (_map(details['contentRating'])['ytRating'] == 'ytAgeRestricted')
        continue;
      final blocked = restriction['blocked'];
      final allowed = restriction['allowed'];
      if ((blocked is List && blocked.contains(region)) ||
          (allowed is List && !allowed.contains(region))) {
        if (id == linkedVideo) {
          throw const YouTubeApiException(
            YouTubeApiErrorKind.regionalRestriction,
          );
        }
        continue;
      }
      final seconds = parseIsoDurationSeconds(_text(details['duration']));
      final title = _label(snippet['title']);
      if (seconds == 0 || title.isEmpty) continue;
      final channel = _text(snippet['channelId']);
      final owner = _text(snippet['channelTitle']);
      final topic = _topic.hasMatch(owner);
      final language = _text(snippet['defaultAudioLanguage']);
      final track = MusicTrack.youtube(
        videoId: id,
        title: title,
        artist: _artist(owner),
        publishedAt: DateTime.tryParse(_text(snippet['publishedAt'])),
        language: language.isEmpty
            ? _text(snippet['defaultLanguage'])
            : language,
        description: _text(snippet['description']),
        madeForKids: status['madeForKids'] == true,
        // A release hint, not a claim that YouTube verified the artist.
        official:
            topic ||
            _vevo.hasMatch(owner) ||
            (details['licensedContent'] == true &&
                _officialRelease.hasMatch(title)),
        artistId: _resourceId.hasMatch(channel) ? channel : null,
        explicit: _explicit.hasMatch(title),
        albumId: album?.id,
        albumTitle: album?.title,
        art: _thumbnail(snippet, videoId: id),
        seconds: seconds,
        isVideo: _video.hasMatch(title) && !topic,
      );
      if (track != null) tracks[id] = track;
    }
    return tracks;
  }

  Future<List<MusicTrack>> fetchTrendingMusic({
    String regionCode = 'ID',
    int maxResults = 20,
    bool refresh = false,
  }) {
    final region = regionCode.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{2}$').hasMatch(region)) {
      return Future.error(
        const YouTubeApiException(YouTubeApiErrorKind.invalidRequest),
      );
    }
    final count = maxResults.clamp(1, _cache.dataSaver ? 12 : 50);
    final key = 'chart:$region:$count';
    return _cache.getOrLoad(
      key,
      () async {
        final params = {
          ..._videoParams,
          'chart': 'mostPopular',
          'regionCode': region,
        };
        try {
          final page = await _request('videos', {
            ...params,
            'videoCategoryId': '10',
            'maxResults': '$count',
          });
          final tracks = _parseVideos(page.items, region: region);
          if (tracks.isNotEmpty) {
            return tracks.values.take(count).toList(growable: false);
          }
        } on YouTubeApiException catch (error) {
          if (error.kind != YouTubeApiErrorKind.notFound) rethrow;
        }
        // Some regions only publish the combined music, games and movies chart.
        final combined = await _request('videos', {
          ...params,
          'maxResults': _cache.dataSaver ? '25' : '50',
        });
        return _parseVideos(
          combined.items,
          region: region,
        ).values.take(count).toList(growable: false);
      },
      ttl: const Duration(minutes: 10),
      refresh: refresh,
    );
  }

  Future<List<MusicTrack>> searchMusic(
    String query, {
    int maxResults = 20,
    bool refresh = false,
  }) async {
    final result = await _cache.request(
      () => _search(
        query,
        filter: MusicSearchFilter.songs,
        maxResults: maxResults,
        refresh: refresh,
        includeMusicVideos: true,
      ),
    );
    return result.songs;
  }

  Future<MusicSearchResult> search(
    String query, {
    MusicSearchFilter filter = MusicSearchFilter.all,
    int maxResults = 20,
    bool refresh = false,
    String? pageToken,
    Future<void>? abortTrigger,
  }) => _cache.request(
    () => _search(
      query,
      filter: filter,
      maxResults: maxResults,
      refresh: refresh,
      pageToken: pageToken,
    ),
    abortTrigger: abortTrigger,
  );

  Future<MusicSearchResult> _search(
    String query, {
    required MusicSearchFilter filter,
    required int maxResults,
    required bool refresh,
    bool includeMusicVideos = false,
    String? pageToken,
  }) async {
    final q = query.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (q.isEmpty) return const MusicSearchResult(query: '');
    if (q.contains('://') || _shareHost.hasMatch(q)) {
      return _linkedResult(q, filter, refresh, includeMusicVideos);
    }
    final type = switch (filter) {
      MusicSearchFilter.all => 'video,channel,playlist',
      MusicSearchFilter.songs || MusicSearchFilter.videos => 'video',
      MusicSearchFilter.artists => 'channel',
      MusicSearchFilter.albums || MusicSearchFilter.playlists => 'playlist',
    };
    final term =
        filter == MusicSearchFilter.albums &&
            !_album.hasMatch(q) &&
            !_single.hasMatch(q)
        ? '$q album'
        : q;
    final count = maxResults.clamp(1, _cache.dataSaver ? 12 : 50);
    // One search page costs the same regardless of size. For sections split
    // locally, request enough candidates before filtering, not another search.
    final pageSize =
        !_cache.dataSaver && (type == 'video' || type == 'playlist')
        ? 50
        : count;
    // A shared 50-video page can contain more matching songs or videos than
    // fit in this section. Drain it locally before spending another request.
    var token = pageToken ?? '';
    var skip = 0;
    if (token.startsWith('nova:')) {
      final end = token.indexOf(':', 5);
      skip = end < 0 ? -1 : int.tryParse(token.substring(5, end)) ?? -1;
      if (skip < 1 || skip >= 50) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidRequest);
      }
      token = token.substring(end + 1);
    }
    final key =
        'search:$type:$pageSize:${token.length}:$token:${term.toLowerCase()}';
    final page = await _cache.getOrLoad(
      key,
      () => _request('search', {
        'part': 'snippet',
        'fields': type == 'video' ? 'nextPageToken,items(id/videoId)' : 'nextPageToken,items(id,snippet(title,channelTitle,channelId,thumbnails,publishedAt))',
        if (token.isNotEmpty) 'pageToken': token,
        'q': term,
        'type': type,
        'maxResults': '$pageSize',
        'regionCode': 'ID',
        if (type == 'channel') 'topicId': '/m/04rlf', // Music
        if (type == 'video') ...{
          'videoCategoryId': '10',
          'videoEmbeddable': 'true',
          'videoSyndicated': 'true',
        },
      }),
      ttl: const Duration(minutes: 15),
      refresh: refresh,
    );
    if (token.isNotEmpty && token == page.next) {
      throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
    }
    String? next(int matches) => matches > skip + count
        ? 'nova:${skip + count}:$token'
        : page.next.isEmpty
        ? null
        : page.next;
    final ids = <String>{};
    final artists = <String, MusicArtist>{};
    final albums = <String, MusicAlbum>{};
    final playlists = <String, MusicAlbum>{};
    for (final item in page.items) {
      final id = _map(item['id']);
      final video = _text(id['videoId']);
      if (_videoId.hasMatch(video)) {
        if (type == 'video' || filter == MusicSearchFilter.all) ids.add(video);
        continue;
      }
      final snippet = _map(item['snippet']);
      final channel = _text(id['channelId']);
      final playlist = _text(id['playlistId']);
      if (_resourceId.hasMatch(channel) &&
          (type == 'channel' || filter == MusicSearchFilter.all)) {
        final name = _artist(snippet['title']);
        if (name.isEmpty || artists.containsKey(channel)) continue;
        artists[channel] = MusicArtist(
          id: channel,
          name: name,
          thumbnail: _thumbnail(snippet),
        );
      } else if (_resourceId.hasMatch(playlist) &&
          (type == 'playlist' || filter == MusicSearchFilter.all)) {
        if (playlists.containsKey(playlist) || albums.containsKey(playlist)) {
          continue;
        }
        final collection = _collection(playlist, item);
        if (collection == null) continue;
        if (collection.isPlaylist) {
          if (filter != MusicSearchFilter.albums)
            playlists[playlist] = collection;
        } else if (filter != MusicSearchFilter.playlists) {
          albums[playlist] = collection;
        }
      }
    }
    final hasCollections =
        artists.isNotEmpty || albums.isNotEmpty || playlists.isNotEmpty;
    List<MusicTrack> tracks;
    try {
      tracks = await _videos(ids.toList(growable: false), refresh: refresh);
    } on YouTubeApiException {
      if (!hasCollections) rethrow;
      // The mixed search page already contains usable artist/playlist results.
      // Don't spend another search request when videos.list itself failed.
      ids.clear();
      tracks = const [];
    }
    if (includeMusicVideos) {
      return MusicSearchResult(
        query: q,
        songs: tracks.length <= count ? tracks : tracks.sublist(0, count),
      );
    }
    // Mixed searches cannot specify videoCategoryId or videoEmbeddable.
    if (filter == MusicSearchFilter.all &&
        token.isEmpty &&
        ids.isNotEmpty &&
        tracks.isEmpty) {
      try {
        tracks = await searchMusic(q, maxResults: count, refresh: refresh);
      } on YouTubeApiException {
        if (!hasCollections) rethrow;
      }
    }
    if (filter == MusicSearchFilter.all && tracks.length > count) {
      tracks = tracks.sublist(0, count);
    }
    // Data API v3 exposes music as videos, not distinct song resources. Use
    // explicit MV labels and Topic uploads to separate sections when known.
    final songs = <MusicTrack>[];
    final videos = <MusicTrack>[];
    var matches = 0;
    for (final track in tracks) {
      if (track.isVideo
          ? filter == MusicSearchFilter.songs
          : filter == MusicSearchFilter.videos)
        continue;
      if (matches++ < skip) continue;
      if (matches > skip + count) break;
      (track.isVideo ? videos : songs).add(track);
    }
    return MusicSearchResult(
      query: q,
      songs: songs,
      videos: videos,
      rankedTracks: filter == MusicSearchFilter.all ? tracks : null,
      artists: artists.values.take(count).toList(growable: false),
      albums: albums.values.skip(skip).take(count).toList(growable: false),
      playlists: playlists.values
          .skip(skip)
          .take(count)
          .toList(growable: false),
      nextPageToken: next(switch (filter) {
        MusicSearchFilter.albums => albums.length,
        MusicSearchFilter.playlists => playlists.length,
        _ => matches,
      }),
    );
  }

  static final _shareHost = RegExp(
    r'^(?:(?:www\.|music\.|m\.)?youtube\.com|youtu\.be)/',
    caseSensitive: false,
  );

  static Uri? _shareUri(String query) {
    final uri = Uri.tryParse(
      _shareHost.hasMatch(query) ? 'https://$query' : query,
    );
    if (uri == null ||
        uri.userInfo.isNotEmpty ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        !const {
          'youtube.com',
          'www.youtube.com',
          'music.youtube.com',
          'm.youtube.com',
          'youtu.be',
        }.contains(uri.host)) {
      return null;
    }
    return uri;
  }

  static String? _linkedPlaylist(Uri uri, List<String> path) {
    final id = switch (path) {
      ['browse', final id] when id.startsWith('VL') => id.substring(2),
      ['playlist'] ||
      ['watch'] ||
      ['embed', 'videoseries'] => uri.queryParameters['list'],
      [final video] when uri.host == 'youtu.be' && _videoId.hasMatch(video) =>
        uri.queryParameters['list'],
      _ => null,
    };
    return id != null && _resourceId.hasMatch(id) ? id : null;
  }

  static String? playlistId(String input) {
    final uri = _shareUri(input.trim());
    if (uri == null) return null;
    return _linkedPlaylist(
      uri,
      uri.pathSegments.where((s) => s.isNotEmpty).toList(),
    );
  }

  // Resolve share links directly, without forwarding tracking parameters.
  Future<MusicSearchResult> _linkedResult(
    String query,
    MusicSearchFilter filter,
    bool refresh,
    bool includeMusicVideos,
  ) async {
    final empty = MusicSearchResult(query: query);
    final uri = _shareUri(query);
    if (uri == null) return empty;
    final path = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    final video = switch (path) {
      [final id] when uri.host == 'youtu.be' => id,
      ['watch'] => uri.queryParameters['v'],
      ['shorts' || 'embed' || 'live', final id] => id,
      _ => null,
    };
    final list = _linkedPlaylist(uri, path);
    final all = filter == MusicSearchFilter.all;
    final artist = switch (path) {
      ['channel', final id, ...] when _resourceId.hasMatch(id) => id,
      [final handle, ...] when handle.startsWith('@') && handle.length > 1 =>
        handle,
      _ => null,
    };
    if (artist != null) {
      if (!all && filter != MusicSearchFilter.artists) return empty;
      final channel = await _channel(artist, refresh: refresh);
      final snippet = _map(channel?['snippet']);
      final id = _text(channel?['id']);
      final name = _artist(snippet['title']);
      if (name.isEmpty || !_resourceId.hasMatch(id)) return empty;
      return MusicSearchResult(
        query: query,
        artists: [
          MusicArtist(id: id, name: name, thumbnail: _thumbnail(snippet)),
        ],
      );
    }
    if (video != null &&
        _videoId.hasMatch(video) &&
        (all ||
            filter == MusicSearchFilter.songs ||
            filter == MusicSearchFilter.videos)) {
      final track = (await _videos(
        [video],
        refresh: refresh,
        linkedVideo: video,
      )).firstOrNull;
      if (track == null)
        throw const YouTubeApiException(YouTubeApiErrorKind.notFound);
      if (track.isVideo && !includeMusicVideos) {
        return filter == MusicSearchFilter.songs
            ? empty
            : MusicSearchResult(query: query, videos: [track]);
      }
      return filter == MusicSearchFilter.videos
          ? empty
          : MusicSearchResult(query: query, songs: [track]);
    }
    if (list != null &&
        (all ||
            filter == MusicSearchFilter.albums ||
            filter == MusicSearchFilter.playlists)) {
      final header = await _playlistHeader(list, refresh: refresh);
      if (header == null) return empty;
      final collection = _collection(list, header);
      if (collection == null) return empty;
      if (collection.isPlaylist) {
        return filter == MusicSearchFilter.albums
            ? empty
            : MusicSearchResult(query: query, playlists: [collection]);
      }
      return filter == MusicSearchFilter.playlists
          ? empty
          : MusicSearchResult(query: query, albums: [collection]);
    }
    return empty;
  }

  /// Request previews additionally need the video topic categories.
  Future<MusicRequestMetadata> requestMetadata(MusicTrack track) async {
    if (!track.isYouTube) throw ArgumentError('Expected a YouTube track');
    final page = await _request('videos', {
      'id': track.id,
      'part': 'snippet,topicDetails,status',
      'fields': 'items(id,snippet(publishedAt,description),topicDetails/topicCategories,status/privacyStatus)',
    });
    final item = page.items.firstOrNull;
    if (item == null ||
        item['id'] != track.id ||
        _map(item['status'])['privacyStatus'] == 'private') {
      throw const YouTubeApiException(YouTubeApiErrorKind.notFound);
    }
    final snippet = _map(item['snippet']);
    final description = _text(snippet['description']);
    final topics = _map(item['topicDetails'])['topicCategories'];
    String? genre;
    if (topics is List) {
      for (final topic in topics.whereType<String>()) {
        final part = Uri.tryParse(topic)?.pathSegments.lastOrNull;
        if (part == null || !part.toLowerCase().contains('music')) continue;
        genre = part.replaceAll('_', ' ');
        if (genre != 'Music') break;
      }
    }
    return (
      releaseYear: DateTime.tryParse(_text(snippet['publishedAt']))?.year,
      genre: genre,
      description: description.isEmpty ? null : description,
    );
  }

  Future<List<MusicTrack>> fetchVideosByIds(
    List<String> videoIds, {
    bool refresh = false,
  }) => _cache.request(
    () => _videos(
      videoIds.where(_videoId.hasMatch).toSet().toList(growable: false),
      refresh: refresh,
    ),
  );

  Future<List<MusicTrack>> _videos(
    List<String> ids, {
    bool refresh = false,
    ({String id, String title})? album,
    String? accessToken,
    String? linkedVideo,
  }) async {
    if (ids.isEmpty) return const [];
    final tracks = <MusicTrack>[];
    // A playlist may require many 50-id batches. Bound in-flight work, not
    // the whole playlist's duration; each request has its own timeout.
    final window = _cache.dataSaver ? 50 : 150;
    for (var start = 0; start < ids.length; start += window) {
      final end = (start + window).clamp(0, ids.length);
      final batches = <Future<_Page>>[];
      for (var i = start; i < end; i += 50) {
        final param = ids.getRange(i, (i + 50).clamp(0, end)).join(',');
        Future<_Page> load() => _request('videos', {
          ..._videoParams,
          'id': param,
        }, accessToken: accessToken);
        batches.add(
          accessToken != null
              ? load()
              : _cache.getOrLoad(
                  'videos:$param',
                  load,
                  refresh: refresh,
                  shouldCache: (_) => ids.length <= window,
                ),
        );
      }
      final pages = await Future.wait(batches, eagerError: true);
      for (var j = 0; j < pages.length; j++) {
        final videos = _parseVideos(
          pages[j].items,
          region: 'ID',
          album: album,
          onlyPublic: accessToken != null,
          linkedVideo: linkedVideo,
        );
        final offset = start + j * 50;
        for (final id in ids.getRange(offset, (offset + 50).clamp(0, end))) {
          if (videos[id] case final track?) tracks.add(track);
        }
      }
    }
    return tracks;
  }

  static bool _isAlbum(String id, String title) =>
      id.startsWith('OLAK5uy_') ||
      _album.hasMatch(title) ||
      _single.hasMatch(title);
  MusicAlbum? _collection(
    String id,
    _Json item, {
    List<MusicTrack> tracks = const [],
    bool account = false,
  }) {
    final snippet = _map(item['snippet']);
    final count = _map(item['contentDetails'])['itemCount'];
    final title = _label(snippet['title']);
    if (title.isEmpty || !_resourceId.hasMatch(id)) return null;
    final art = _thumbnail(snippet);
    final channel = _text(snippet['channelId']);
    final artist = _artist(snippet['channelTitle']);
    final year = DateTime.tryParse(_text(snippet['publishedAt']))?.year
        .toString();
    return MusicAlbum(
      id: id,
      title: title,
      artist: artist,
      artistId: _resourceId.hasMatch(channel) ? channel : null,
      year: year,
      subtitle: year == null
          ? null
          : [if (artist.isNotEmpty) artist, year].join(' · '),
      thumbnail: art.isEmpty && tracks.isNotEmpty ? tracks.first.art : art,
      isPlaylist: account || !_isAlbum(id, title),
      trackCount: count is int && count >= 0 ? count : null,
      tracks: tracks,
    );
  }

  Future<List<MusicTrack>> _playlistTracks(
    String playlistId, {
    bool uploads = false,
    bool refresh = false,
    String? albumTitle,
    String? accessToken,
  }) async {
    final entries = <({String video, int position, int order})>[];
    final seen = <String>{};
    final pages = <String>{};
    var token = '';
    var offset = 0;
    var needsSort = false;
    do {
      if (!pages.add(token)) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
      }
      final page = await _request('playlistItems', {
        'part': 'snippet,contentDetails,status',
        'fields': 'nextPageToken,items(id,snippet/position,contentDetails/videoId,status/privacyStatus)',
        'playlistId': playlistId,
        'maxResults': uploads && _cache.dataSaver ? '12' : '50',
        if (token.isNotEmpty) 'pageToken': token,
      }, accessToken: accessToken);
      for (final item in page.items) {
        final index = offset++;
        final privacy = _map(item['status'])['privacyStatus'];
        if (privacy == 'private' ||
            (accessToken != null && privacy == 'unlisted'))
          continue;
        final video = _text(_map(item['contentDetails'])['videoId']);
        if (!_videoId.hasMatch(video)) continue;
        final position = _map(item['snippet'])['position'];
        final rank = position is int && position >= 0 ? position : index;
        final itemId = _text(item['id']);
        // A video may occur more than once. Only remove overlapping items,
        // not distinct occurrences of the same song in the source playlist.
        if (!seen.add(itemId.isEmpty ? '$video:$position' : itemId)) continue;
        entries.add((video: video, position: rank, order: index));
        if (rank != index) needsSort = true;
      }
      token = page.next;
      if (uploads || token.isEmpty) {
        if (needsSort) {
          entries.sort(
            (a, b) => a.position == b.position
                ? a.order.compareTo(b.order)
                : a.position.compareTo(b.position),
          );
        }
        final ids = entries.map((entry) => entry.video).toSet();
        final tracks = await _videos(
          ids.toList(growable: false),
          refresh: refresh,
          accessToken: accessToken,
          album: albumTitle == null
              ? null
              : (id: playlistId, title: albumTitle),
        );
        if (tracks.isNotEmpty ||
            token.isEmpty ||
            _cache.dataSaver ||
            pages.length == 2) {
          if (ids.length == entries.length) return tracks;
          final byId = {for (final track in tracks) track.id: track};
          return [
            for (final entry in entries)
              if (byId[entry.video] case final track?) track,
          ];
        }
        // Only artist previews are bounded. Full playlists follow every page.
        entries.clear();
        seen.clear();
      }
    } while (true);
  }

  static const _playlistParams = {
    'part': 'snippet,contentDetails,status',
    'fields': 'nextPageToken,items(id,snippet(title,channelId,channelTitle,thumbnails,publishedAt),contentDetails/itemCount,status/privacyStatus)',
  };

  Future<_Json?> _playlistHeader(
    String id, {
    bool refresh = false,
    String? accessToken,
  }) {
    Future<_Json?> load() async {
      final page = await _request('playlists', {
        ..._playlistParams,
        'id': id,
      }, accessToken: accessToken);
      if (page.items.isEmpty) return null;
      final item = page.items.first;
      if (accessToken == null &&
          _map(item['status'])['privacyStatus'] == 'private')
        return null;
      if ((item['id'] != null && item['id'] != id) ||
          _text(_map(item['snippet'])['title']).isEmpty) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
      }
      return item;
    }

    if (accessToken != null) return load();
    return _cache.getOrLoad(
      'playlist-header:$id',
      load,
      refresh: refresh,
      ttl: const Duration(minutes: 15),
    );
  }

  Future<List<MusicAlbum>> _playlists({
    String? channelId,
    String? accessToken,
  }) async {
    final account = accessToken != null;
    final pages = <String>{};
    final result = <String, MusicAlbum>{};
    var token = '';
    do {
      if (!pages.add(token)) {
        throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
      }
      final page = await _request('playlists', {
        ..._playlistParams,
        if (account) 'mine': 'true' else 'channelId': channelId!,
        'maxResults': '50',
        if (token.isNotEmpty) 'pageToken': token,
      }, accessToken: accessToken);
      for (final item in page.items) {
        if (!account &&
            (_map(item['contentDetails'])['itemCount'] == 0 ||
                _map(item['status'])['privacyStatus'] == 'private'))
          continue;
        final id = _text(item['id']);
        if (result.containsKey(id)) continue;
        final album = _collection(id, item, account: account);
        if (album != null) result[id] = album;
      }
      token = page.next;
    } while (token.isNotEmpty);
    return result.values.toList(growable: false);
  }

  Future<List<MusicAlbum>> channelPlaylists(
    String channelId, {
    bool refresh = false,
  }) async {
    if (!_resourceId.hasMatch(channelId)) return const [];
    return _cache.getOrLoad(
      'channel-playlists:$channelId',
      () => _playlists(channelId: channelId),
      ttl: const Duration(minutes: 30),
      refresh: refresh,
    );
  }

  Future<MusicAlbum?> _playlist(
    String id, {
    bool refresh = false,
    String? accessToken,
  }) async {
    final item = await _playlistHeader(
      id,
      refresh: refresh,
      accessToken: accessToken,
    );
    if (item == null) return null;
    final title = _label(_map(item['snippet'])['title']);
    final tracks = await _playlistTracks(
      id,
      refresh: refresh,
      accessToken: accessToken,
      // Never attach a private collection title or ID to a saved public song.
      albumTitle: accessToken == null && _isAlbum(id, title) ? title : null,
    );
    return _collection(id, item, tracks: tracks, account: accessToken != null);
  }

  Future<MusicAlbum?> fetchPlaylist(
    String playlistId, {
    bool refresh = false,
  }) async {
    final id = playlistId.trim();
    if (!_resourceId.hasMatch(id)) return null;
    return _cache.getOrLoad(
      'playlist:$id',
      () => _playlist(id, refresh: refresh),
      refresh: refresh,
      ttl: const Duration(minutes: 15),
    );
  }

  /// Read-only OAuth calls bypass public caches, including in-flight loads.
  Future<List<MusicAlbum>> accountPlaylists(
    String accessToken, {
    Future<void>? abortTrigger,
  }) => _cache.request(
    () => _playlists(accessToken: accessToken),
    abortTrigger: abortTrigger,
  );

  Future<MusicAlbum?> accountPlaylist(
    String playlistId,
    String accessToken, {
    Future<void>? abortTrigger,
  }) async {
    final id = playlistId.trim();
    if (!_resourceId.hasMatch(id)) return null;
    return _cache.request(
      () => _playlist(id, accessToken: accessToken),
      abortTrigger: abortTrigger,
    );
  }

  Future<_Json?> _channel(String id, {bool refresh = false}) async {
    final page = await _cache.getOrLoad(
      'channel:$id',
      () => _request('channels', {
        'part': 'snippet,contentDetails,statistics',
        'fields': 'items(id,snippet(title,description,thumbnails),contentDetails/relatedPlaylists/uploads,statistics(subscriberCount,hiddenSubscriberCount))',
        if (id.startsWith('@')) 'forHandle': id else 'id': id,
      }),
      refresh: refresh,
      ttl: const Duration(minutes: 15),
    );
    return page.items.firstOrNull;
  }

  static String _uploadsId(_Json? channel) {
    final details = _map(channel?['contentDetails']);
    return _text(_map(details['relatedPlaylists'])['uploads']);
  }

  Future<List<MusicTrack>> _preview(String playlistId, {bool refresh = false}) {
    if (!_resourceId.hasMatch(playlistId)) return Future.value(const []);
    return _cache.getOrLoad(
      'preview:$playlistId',
      () => _playlistTracks(playlistId, uploads: true, refresh: refresh),
      refresh: refresh,
      ttl: const Duration(minutes: 10),
    );
  }

  Future<List<MusicTrack>> channelTracks(
    String channelId, {
    bool refresh = false,
  }) => _cache.request(() async {
    final id = channelId.trim();
    if (!_resourceId.hasMatch(id)) return const <MusicTrack>[];
    return _preview(
      _uploadsId(await _channel(id, refresh: refresh)),
      refresh: refresh,
    );
  });

  Future<_Features> _features(String id, {bool refresh = false}) =>
      _cache.getOrLoad(
        'featured:$id',
        () async {
          final sections = await _request('channelSections', {
            'part': 'contentDetails',
            'fields': 'items(contentDetails(channels,playlists))',
            'channelId': id,
          });
          final ids = <String>{};
          String? playlist;
          for (final section in sections.items) {
            final details = _map(section['contentDetails']);
            if (details['channels'] case List channels) {
              ids.addAll(
                channels.whereType<String>().where(_resourceId.hasMatch),
              );
            }
            if (details['playlists'] case List lists) {
              playlist ??= lists
                  .whereType<String>()
                  .where(_resourceId.hasMatch)
                  .firstOrNull;
            }
          }
          ids.remove(id);
          return (
            channels: ids.take(12).toList(growable: false),
            playlist: playlist,
          );
        },
        ttl: const Duration(minutes: 15),
        refresh: refresh,
      );

  // Fetch names and upload IDs together. channels.list need not return them in
  // the artist's chosen order, and can omit unavailable channels entirely.
  Future<List<_Json>> _featuredChannels(
    List<String> ids, {
    bool refresh = false,
  }) async {
    if (ids.isEmpty) return const [];
    if (ids.length == 1) {
      final channel = await _channel(ids.single, refresh: refresh);
      return [if (channel != null) channel];
    }
    return _cache.getOrLoad(
      'featured-channels:${ids.join(',')}',
      () async {
        final channels = await _request('channels', {
          'part': 'snippet,contentDetails',
          'id': ids.join(','),
          'maxResults': '${ids.length}',
          'fields': 'items(id,snippet(title,thumbnails),contentDetails/relatedPlaylists/uploads)',
        });
        final byId = <String, _Json>{
          for (final item in channels.items) _text(item['id']): item,
        };
        return [
          for (final id in ids)
            if (byId[id] case final item?) item,
        ];
      },
      ttl: const Duration(minutes: 15),
      refresh: refresh,
    );
  }

  Future<List<MusicArtist>> _featuredArtists(String id) async {
    final features = await _features(id);
    final entries = await _featuredChannels(features.channels);
    final artists = <MusicArtist>[];
    for (final item in entries) {
      final channel = _text(item['id']);
      final snippet = _map(item['snippet']);
      final name = _artist(snippet['title']);
      if (name.isEmpty || channel.isEmpty) continue;
      artists.add(
        MusicArtist(id: channel, name: name, thumbnail: _thumbnail(snippet)),
      );
    }
    return artists;
  }

  /// Use the artist's own curation instead of unrelated chart tracks or a
  /// search per song. Previews and channel relationships are shared by seeds.
  Future<List<MusicTrack>> relatedUploads(
    String channelId,
    String seedId, {
    bool refresh = false,
  }) => _cache.request(() async {
    final id = channelId.trim();
    if (!_resourceId.hasMatch(id)) return const <MusicTrack>[];
    YouTubeApiException? failure;
    Future<T> available<T>(Future<T> request, T empty) async {
      try {
        return await request;
      } on YouTubeApiException catch (error) {
        if (error.kind != YouTubeApiErrorKind.notFound) failure ??= error;
        return empty;
      }
    }

    Future<List<List<MusicTrack>>> curated() async {
      final features = await available<_Features>(
        _features(id, refresh: refresh),
        const (channels: <String>[], playlist: null),
      );
      final channels = await available(
        _featuredChannels(features.channels, refresh: refresh),
        const <_Json>[],
      );
      final previews = <String>{
        if (features.playlist case final playlist?) playlist,
        ...channels.map(_uploadsId).where(_resourceId.hasMatch),
      };
      return Future.wait(
        previews
            .take(2)
            .map(
              (playlist) => available(
                _preview(playlist, refresh: refresh),
                const <MusicTrack>[],
              ),
            ),
      );
    }

    late List<MusicTrack> own;
    List<List<MusicTrack>> other = const [];
    await Future.wait<void>([
      available(
        channelTracks(id, refresh: refresh),
        const <MusicTrack>[],
      ).then((value) => own = value),
      if (!_cache.dataSaver) curated().then((value) => other = value),
    ], eagerError: true);
    final seen = <String>{seedId};
    final tracks = <MusicTrack>[];
    final queues = [own.iterator, for (final songs in other) songs.iterator];
    while (queues.isNotEmpty) {
      queues.removeWhere((queue) {
        while (queue.moveNext()) {
          if (seen.add(queue.current.id)) {
            tracks.add(queue.current);
            return false;
          }
        }
        return true;
      });
    }
    if (tracks.isEmpty && failure != null) throw failure!;
    return tracks;
  });

  Future<MusicArtist?> fetchArtist(String channelId) async {
    final id = channelId.trim();
    if (!_resourceId.hasMatch(id)) return null;
    YouTubeApiException? failure;
    Future<T> optional<T>(Future<T> request, T empty) async {
      try {
        return await request;
      } on YouTubeApiException catch (error) {
        if (error.kind == YouTubeApiErrorKind.notFound) return empty;
        failure ??= error;
        return empty;
      }
    }

    return _cache.getOrLoad(
      'artist:$id',
      () async {
        final channel = await _channel(id);
        if (channel == null) return null;
        final snippet = _map(channel['snippet']);
        final name = _artist(snippet['title']);
        if (name.isEmpty)
          throw const YouTubeApiException(YouTubeApiErrorKind.invalidResponse);
        final stats = _map(channel['statistics']);
        final subscribers = _text(stats['subscriberCount']);
        late List<MusicTrack> songs;
        late List<MusicAlbum> playlists;
        List<MusicArtist> related = const [];
        await Future.wait<void>([
          optional(
            _preview(_uploadsId(channel)),
            const <MusicTrack>[],
          ).then((value) => songs = value),
          if (!_cache.dataSaver)
            optional(
              _featuredArtists(id),
              const <MusicArtist>[],
            ).then((value) => related = value),
          optional(
            channelPlaylists(id),
            const <MusicAlbum>[],
          ).then((value) => playlists = value),
        ], eagerError: true);
        final collections = <MusicAlbum>[];
        final singles = <MusicAlbum>[];
        for (final album in playlists) {
          (_single.hasMatch(album.title) ? singles : collections).add(album);
        }
        if (failure != null &&
            songs.isEmpty &&
            collections.isEmpty &&
            singles.isEmpty &&
            related.isEmpty) {
          throw failure!;
        }
        return MusicArtist(
          id: id,
          name: name,
          thumbnail: _thumbnail(snippet),
          description: _text(snippet['description']),
          subscribers:
              subscribers.isEmpty || stats['hiddenSubscriberCount'] == true
              ? null
              : subscribers,
          topSongs: songs,
          albums: collections,
          singles: singles,
          relatedArtists: related,
        );
      },
      ttl: const Duration(minutes: 15),
      shouldCache: (_) => failure == null,
    );
  }

  void dispose() {
    _http.dispose();
    _cache.clear();
  }
}
