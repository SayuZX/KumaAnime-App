// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

class VideoStream {
  /// The quality of the video stream.
  ///
  /// The format for quality is recommended to be "\<quality_string> [\<size>]".
  ///
  /// for example: "1080p [260 MB]" or "multi-quality"
  ///
  /// the size part is optional and can be omitted if unknown
  final String quality;

  /// The URL of the video. Can be a direct link to the video file or a stream playlist like m3u8 or dash
  final String url;

  /// The URL of the subtitle file, if available
  final String? subtitle;

  /// The format of the subtitle file, if available
  final String? subtitleFormat;

  /// The server name or identifier
  final String server;

  /// Whether this stream is a backup stream
  final bool backup;

  /// The custom headers to be used when making requests to the video URL, optional unless required to access the stream
  final Map<String, String>? customHeaders;

  final String? sourceId;
  final String? animeId;
  final String? episodeId;
  final int? episodeNumber;
  final String? serverId;

  VideoStream({
    required this.quality,
    required this.url,
    required this.server,
    required this.backup,
    this.subtitleFormat = null,
    this.subtitle = null,
    this.customHeaders = null,
    this.sourceId,
    this.animeId,
    this.episodeId,
    this.episodeNumber,
    this.serverId,
  });

  String get resolvedServerId => (serverId == null || serverId!.trim().isEmpty)
      ? AnimeStreamContext.normalizeId(server)
      : AnimeStreamContext.normalizeId(serverId!);

  String get cacheKey => AnimeStreamContext.composeKey([
        sourceId,
        animeId,
        episodeId,
        resolvedServerId,
      ]);

  String get dedupKey => AnimeStreamContext.composeKey([
        cacheKey,
        quality,
        url,
      ]);

  bool get hasCompleteProvenance =>
      (sourceId?.trim().isNotEmpty ?? false) &&
      (animeId?.trim().isNotEmpty ?? false) &&
      (episodeId?.trim().isNotEmpty ?? false) &&
      episodeNumber != null &&
      resolvedServerId.isNotEmpty;

  bool canBindTo(AnimeStreamContext context) {
    bool compatibleId(String? actual, String expected) =>
        actual == null ||
        actual.trim().isEmpty ||
        actual.trim() == expected.trim();
    final compatibleSource = sourceId == null ||
        sourceId!.trim().isEmpty ||
        AnimeStreamContext.normalizeId(sourceId!) ==
            AnimeStreamContext.normalizeId(context.sourceId);

    return compatibleSource &&
        compatibleId(animeId, context.animeId) &&
        compatibleId(episodeId, context.episodeId) &&
        (episodeNumber == null || episodeNumber == context.episodeNumber);
  }

  VideoStream withContext(AnimeStreamContext context) {
    if (!canBindTo(context)) {
      throw StateError(
        'Stream provenance does not match the requested anime episode.',
      );
    }
    return VideoStream(
      quality: quality,
      url: url,
      server: server,
      backup: backup,
      subtitleFormat: subtitleFormat,
      subtitle: subtitle,
      customHeaders: customHeaders,
      sourceId: context.sourceId,
      animeId: context.animeId,
      episodeId: context.episodeId,
      episodeNumber: context.episodeNumber,
      serverId: resolvedServerId,
    );
  }

  @override
  String toString() {
    return 'VideoStream(quality: $quality, url: $url, subtitle: $subtitle, subtitleFormat: $subtitleFormat, server: $server, backup: $backup, customHeaders: $customHeaders, sourceId: $sourceId, animeId: $animeId, episodeId: $episodeId, episodeNumber: $episodeNumber, serverId: $serverId)';
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'quality': quality,
      'url': url,
      'subtitle': subtitle,
      'subtitleFormat': subtitleFormat,
      'server': server,
      'backup': backup,
      'customHeaders': customHeaders,
      'sourceId': sourceId,
      'animeId': animeId,
      'episodeId': episodeId,
      'episodeNumber': episodeNumber,
      'serverId': serverId,
    };
  }

  factory VideoStream.fromMap(Map<String, dynamic> map) {
    return VideoStream(
      quality: map['quality'] as String,
      url: map['url'] as String,
      subtitle: map['subtitle'] != null ? map['subtitle'] as String : null,
      subtitleFormat:
          map['subtitleFormat'] != null ? map['subtitleFormat'] : null,
      server: map['server'] as String,
      backup: map['backup'] as bool,
      customHeaders: map['customHeaders'] != null
          ? Map<String, String>.from(map['customHeaders'] as Map)
          : null,
      sourceId: map['sourceId'] as String?,
      animeId: map['animeId'] as String?,
      episodeId: map['episodeId'] as String?,
      episodeNumber: map['episodeNumber'] is int
          ? map['episodeNumber'] as int
          : int.tryParse('${map['episodeNumber'] ?? ''}'),
      serverId: map['serverId'] as String?,
    );
  }

  String toJson() => json.encode(toMap());

  factory VideoStream.fromJson(String source) =>
      VideoStream.fromMap(json.decode(source) as Map<String, dynamic>);
}

class EpisodeDetails {
  /// The episode link or id to be parsed in getStreams function
  final String episodeLink;

  /// Episode number
  final int episodeNumber;

  /// Episode thumbnail url, if available
  final String? thumbnail;

  /// Episode title, if available
  final String? episodeTitle;

  /// Description about the episode. if any
  final String? description;

  /// Dub availability
  final bool? hasDub;

  /// Filler Episode
  final bool? isFiller;

  /// Additional data for processing if required in getStreams function
  final String? metadata;

  final String? sourceId;
  final String? animeId;
  final String? episodeId;

  EpisodeDetails({
    required this.episodeLink,
    required this.episodeNumber,
    this.thumbnail = null,
    this.episodeTitle = null,
    this.hasDub = false,
    this.isFiller = false,
    this.metadata = null,
    this.description = null,
    this.sourceId,
    this.animeId,
    this.episodeId,
  });

  AnimeStreamContext? get streamContext {
    final source = sourceId?.trim() ?? '';
    final anime = animeId?.trim() ?? '';
    final episode = (episodeId ?? episodeLink).trim();
    if (source.isEmpty || anime.isEmpty || episode.isEmpty) return null;
    return AnimeStreamContext(
      sourceId: source,
      animeId: anime,
      episodeId: episode,
      episodeNumber: episodeNumber,
    );
  }

  EpisodeDetails withProvenance({
    required String sourceId,
    required String animeId,
    String? episodeId,
  }) {
    return EpisodeDetails(
      episodeLink: episodeLink,
      episodeNumber: episodeNumber,
      thumbnail: thumbnail,
      episodeTitle: episodeTitle,
      description: description,
      hasDub: hasDub,
      isFiller: isFiller,
      metadata: metadata,
      sourceId: sourceId,
      animeId: animeId,
      episodeId: episodeId ?? this.episodeId ?? episodeLink,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'episodeLink': episodeLink,
      'episodeNumber': episodeNumber,
      'thumbnail': thumbnail,
      'episodeTitle': episodeTitle,
      'hasDub': hasDub,
      'isFiller': isFiller,
      'metadata': metadata,
      'description': description,
      'sourceId': sourceId,
      'animeId': animeId,
      'episodeId': episodeId,
    };
  }

  factory EpisodeDetails.fromMap(Map<String, dynamic> map) {
    final episodeNumber = map['episodeNumber'];
    final isFiller = map['isFiller'];
    return EpisodeDetails(
      episodeLink: map['episodeLink'] as String,
      episodeNumber:
          episodeNumber is int ? episodeNumber : int.parse(episodeNumber),
      thumbnail: map['thumbnail'] != null ? map['thumbnail'] as String : null,
      episodeTitle:
          map['episodeTitle'] != null ? map['episodeTitle'] as String : null,
      hasDub: map['hasDub'] != null
          ? map['hasDub'] is bool
              ? map['hasDub']
              : bool.parse(map['hasDub'])
          : null,
      isFiller: isFiller != null
          ? isFiller is bool
              ? isFiller
              : bool.parse(isFiller)
          : null,
      metadata: map['metadata'] != null ? map['metadata'] as String : null,
      description: map['description'] as String?,
      sourceId: map['sourceId'] as String?,
      animeId: map['animeId'] as String?,
      episodeId: map['episodeId'] as String?,
    );
  }

  String toJson() => json.encode(toMap());

  factory EpisodeDetails.fromJson(String source) =>
      EpisodeDetails.fromMap(json.decode(source) as Map<String, dynamic>);

  @override
  String toString() {
    return 'EpisodeDetails(episodeLink: $episodeLink, episodeNumber: $episodeNumber, thumbnail: $thumbnail, episodeTitle: $episodeTitle, description: $description, hasDub: $hasDub, isFiller: $isFiller, metadata: $metadata, sourceId: $sourceId, animeId: $animeId, episodeId: $episodeId)';
  }
}

class AnimeStreamContext {
  final String sourceId;
  final String animeId;
  final String episodeId;
  final int episodeNumber;

  const AnimeStreamContext({
    required this.sourceId,
    required this.animeId,
    required this.episodeId,
    required this.episodeNumber,
  });

  String cacheKeyFor(String serverId) => composeKey([
        sourceId,
        animeId,
        episodeId,
        serverId,
      ]);

  static String normalizeId(String value) =>
      value.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '-');

  static String composeKey(Iterable<String?> parts) =>
      parts.map((part) => Uri.encodeComponent((part ?? '').trim())).join(':');
}
