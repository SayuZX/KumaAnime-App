class SubtitleTrack {
  final String language;
  final String url;
  final String format;
  final String? source;
  final String? note;
  final int? episode;

  const SubtitleTrack({
    required this.language,
    required this.url,
    required this.format,
    this.source,
    this.note,
    this.episode,
  });

  Map<String, dynamic> toMap() {
    return {
      'language': language,
      'url': url,
      'format': format,
      'source': source,
      'note': note,
      'episode': episode,
    };
  }

  factory SubtitleTrack.fromMap(Map<String, dynamic> map) {
    return SubtitleTrack(
      language: map['language'] as String,
      url: map['url'] as String,
      format: map['format'] as String,
      source: map['source'] as String?,
      note: map['note'] as String?,
      episode: map['episode'] as int?,
    );
  }
}
