enum CyberfortErrorKind { network, timeout, http, blocked, notFound, invalidResponse }

class CyberfortException implements Exception {
  final CyberfortErrorKind kind;
  final int? statusCode;
  final String url;
  final String message;

  const CyberfortException(this.kind, {this.statusCode, this.url = '', this.message = ''});

  bool get retryable =>
      kind == CyberfortErrorKind.network ||
      kind == CyberfortErrorKind.timeout ||
      (kind == CyberfortErrorKind.http && (statusCode ?? 0) >= 500);

  @override
  String toString() =>
      'CyberfortException(${kind.name}${statusCode != null ? ' $statusCode' : ''}) $url $message'.trim();
}

class CyberfortEntry {
  final String postId;
  final String slug;
  final String title;
  final int? year;
  final double? rating;
  final int? episodes;
  final String type;
  final String? duration;
  final List<String> genres;
  final List<String> countries;
  final String? releaseText;
  final String? releaseIso;
  final List<String> directors;
  final String watchUrl;
  final bool isAdult;

  const CyberfortEntry({
    required this.postId,
    required this.slug,
    required this.title,
    required this.watchUrl,
    this.year,
    this.rating,
    this.episodes,
    this.type = 'Movie',
    this.duration,
    this.genres = const [],
    this.countries = const [],
    this.releaseText,
    this.releaseIso,
    this.directors = const [],
    this.isAdult = false,
  });

  bool get isSeries => episodes != null || type.toLowerCase().contains('tv') || type.toLowerCase().contains('series');

  String? get country => countries.isEmpty ? null : countries.join(', ');

  String? get director => directors.isEmpty ? null : directors.join(', ');

  Map<String, dynamic> toMap() => {
        'postId': postId,
        'slug': slug,
        'title': title,
        'year': year,
        'rating': rating,
        'episodes': episodes,
        'type': type,
        'duration': duration,
        'genres': genres,
        'countries': countries,
        'releaseText': releaseText,
        'releaseIso': releaseIso,
        'directors': directors,
        'watchUrl': watchUrl,
        'isAdult': isAdult,
      };
}

String cyberfortString(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String? cyberfortOptString(dynamic value) {
  final s = cyberfortString(value);
  return s.isEmpty ? null : s;
}

int? cyberfortInt(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(cyberfortString(value).replaceAll(RegExp(r'[.,]'), ''));
}

double? cyberfortDouble(dynamic value) {
  if (value is num) return value.toDouble();
  final m = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(cyberfortString(value));
  if (m == null) return null;
  return double.tryParse(m.group(0)!.replaceAll(',', '.'));
}
