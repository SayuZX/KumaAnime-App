class SubSourceSearchResult {
  final int? id;
  final String title;
  final String link;
  final String? type;
  final int? releaseYear;

  const SubSourceSearchResult({
    this.id,
    required this.title,
    required this.link,
    this.type,
    this.releaseYear,
  });

  factory SubSourceSearchResult.fromMap(Map<String, dynamic> map) {
    return SubSourceSearchResult(
      id: map['id'] is int ? map['id'] as int : int.tryParse('${map['id']}'),
      title: (map['title'] ?? '').toString(),
      link: (map['link'] ?? '').toString(),
      type: map['type']?.toString(),
      releaseYear: map['releaseYear'] is int
          ? map['releaseYear'] as int
          : int.tryParse('${map['releaseYear']}'),
    );
  }
}

class SubSourceSubtitle {
  final int? id;
  final String language;
  final String releaseInfo;
  final String link;
  final String? releaseType;
  final bool hearingImpaired;

  const SubSourceSubtitle({
    this.id,
    required this.language,
    required this.releaseInfo,
    required this.link,
    this.releaseType,
    this.hearingImpaired = false,
  });

  factory SubSourceSubtitle.fromMap(Map<String, dynamic> map) {
    return SubSourceSubtitle(
      id: map['id'] is int ? map['id'] as int : int.tryParse('${map['id']}'),
      language: (map['language'] ?? '').toString(),
      releaseInfo: (map['release_info'] ?? map['releaseInfo'] ?? '').toString(),
      link: (map['link'] ?? '').toString(),
      releaseType: (map['release_type'] ?? map['releaseType'])?.toString(),
      hearingImpaired:
          map['hearing_impaired'] == 1 || map['hearing_impaired'] == true,
    );
  }
}
