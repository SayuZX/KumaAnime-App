/// One title in Nova's device history. `watched` counts completed episodes;
/// `episode` is the one-based playback slot, not the provider's display number.
final class WatchHistoryEntry {
  const WatchHistoryEntry({
    required this.id,
    required this.title,
    required this.coverImage,
    required this.watched,
    this.totalEpisodes,
    this.rating,
    this.sourceKey,
    this.sourceId,
    this.episode,
    this.fraction = 0,
    this.updatedAt = 0,
  });

  final int id;
  final String title;
  final String coverImage;
  final int watched;
  final int? totalEpisodes;
  final double? rating;
  final String? sourceKey;
  final String? sourceId;
  final int? episode;
  final double fraction;
  final int updatedAt;

  static const completedFraction = .9;
  static const watchedFraction = .75;

  String get key => identity(id, title, sourceKey);
  static String identity(int id, String title, [String? sourceKey]) {
    if (id > 0) return 'id:$id';
    if (sourceKey != null && sourceKey.isNotEmpty) return 'source:$sourceKey';
    return 'title:${title.trim().toLowerCase()}';
  }

  bool matchesSession(Map? session) {
    if (session == null) return false;
    if (id > 0) return id == session['showId'];
    if (sourceKey != null) return sourceKey == session['contentId'];
    return title == session['title'] && (session['showId'] ?? 0) == 0;
  }

  bool get canResume =>
      episode != null && fraction > 0 && fraction < completedFraction;
  bool get inProgress =>
      canResume ||
      (watched > 0 && ((totalEpisodes ?? 0) <= 0 || watched < totalEpisodes!));
  int get displayEpisode => canResume ? episode! : watched;
  double? get progress {
    if (canResume) return fraction;
    final total = totalEpisodes ?? 0;
    if (total <= 0 || watched <= 0) return null;
    return (watched / total).clamp(0.0, 1.0);
  }

  static int? _integer(Object? value) => switch (value) {
    num number when number.isFinite => number.toInt(),
    String text => int.tryParse(text),
    _ => null,
  };

  static double? _decimal(Object? value) {
    final n = switch (value) {
      num number => number.toDouble(),
      String text => double.tryParse(text),
      _ => null,
    };
    return n != null && n.isFinite ? n : null;
  }

  static String keyOf(Map row) => identity(
    _integer(row['id']) ?? 0,
    (row['title'] ?? '').toString(),
    row['sourceKey'] as String?,
  );

  static WatchHistoryEntry? decode(Object? raw, int index) {
    if (raw is! Map) return null;
    final title = (raw['title'] ?? '').toString().trim();
    if (title.isEmpty) return null;
    return WatchHistoryEntry(
      id: _integer(raw['id']) ?? 0,
      title: title,
      coverImage: (raw['imageUrl'] ?? '').toString(),
      watched: _integer(raw['watched']) ?? 0,
      totalEpisodes: _integer(raw['totalEpisodes']),
      rating: _decimal(raw['rating']),
      updatedAt: _integer(raw['updatedAt']) ?? index,
      sourceKey: raw['sourceKey'] as String?,
      sourceId: raw['sourceId'] as String?,
      episode: _integer(raw['episode']),
      fraction: (_decimal(raw['fraction']) ?? 0.0).clamp(0.0, 1.0),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'title': title.trim(),
    'imageUrl': coverImage,
    'watched': watched,
    'updatedAt': updatedAt,
    if (totalEpisodes != null) 'totalEpisodes': totalEpisodes,
    if (rating != null) 'rating': rating,
    if (sourceKey != null) 'sourceKey': sourceKey,
    if (sourceId != null) 'sourceId': sourceId,
    if (episode != null) 'episode': episode,
    'fraction': fraction,
  };
}
