import 'package:kumaanime/core/anime/providers/types.dart';

enum Lk21ErrorKind { network, timeout, http, blocked, notFound, invalidResponse }

class Lk21Exception implements Exception {
  final Lk21ErrorKind kind;
  final int? statusCode;
  final String url;
  final String message;

  const Lk21Exception(this.kind, {this.statusCode, this.url = '', this.message = ''});

  bool get retryable =>
      kind == Lk21ErrorKind.network ||
      kind == Lk21ErrorKind.timeout ||
      (kind == Lk21ErrorKind.http && (statusCode ?? 0) >= 500);

  @override
  String toString() => 'Lk21Exception(${kind.name}${statusCode != null ? ' $statusCode' : ''}) $url $message'.trim();
}

String lk21String(dynamic value) {
  if (value == null) return '';
  return value.toString().trim();
}

String? lk21OptString(dynamic value) {
  final s = lk21String(value);
  return s.isEmpty ? null : s;
}

int? lk21Int(dynamic value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(lk21String(value));
}

double? lk21Double(dynamic value) {
  if (value is num) return value.toDouble();
  final m = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(lk21String(value));
  if (m == null) return null;
  return double.tryParse(m.group(0)!.replaceAll(',', '.'));
}

class Lk21Genre {
  final String title;
  final String genreId;
  Lk21Genre({required this.title, required this.genreId});

  Map<String, dynamic> toMap() => {'title': title, 'genreId': genreId};

  factory Lk21Genre.fromMap(Map<dynamic, dynamic> m) =>
      Lk21Genre(title: lk21String(m['title']), genreId: lk21String(m['genreId']));
}

class Lk21Film {
  final String filmId;
  final String title;
  final String poster;
  final String? quality;
  final double? rating;
  final int? year;
  final String? duration;
  final List<String> genres;
  final String type;
  final String source;

  Lk21Film({
    required this.filmId,
    required this.title,
    required this.poster,
    this.quality,
    this.rating,
    this.year,
    this.duration,
    this.genres = const [],
    this.type = 'movie',
    this.source = 'lk21',
  });

  bool get isSeries => type == 'series';

  bool get isPencuri => source == 'pencuri';

  bool get isCyberfort => source == 'cyberfort';

  bool get isArchive => source == 'archive';

  Map<String, dynamic> toMap() => {
        'filmId': filmId,
        'title': title,
        'poster': poster,
        'quality': quality,
        'rating': rating,
        'year': year,
        'duration': duration,
        'genres': genres,
        'type': type,
        'source': source,
      };

  factory Lk21Film.fromMap(Map<dynamic, dynamic> m) => Lk21Film(
        filmId: lk21String(m['filmId']),
        title: lk21String(m['title']),
        poster: lk21String(m['poster']),
        quality: lk21OptString(m['quality']),
        rating: lk21Double(m['rating']),
        year: lk21Int(m['year']),
        duration: lk21OptString(m['duration']),
        genres: m['genres'] is List ? (m['genres'] as List).map(lk21String).where((e) => e.isNotEmpty).toList() : const [],
        type: lk21OptString(m['type']) ?? 'movie',
        source: lk21OptString(m['source']) ?? 'lk21',
      );
}

class Lk21Server {
  final String name;
  final String label;
  final String url;

  const Lk21Server({required this.name, required this.label, required this.url});

  Map<String, String> toMap() => {'name': name, 'url': url};
}

class Lk21FilmDetail {
  final String filmId;
  final String title;
  final String poster;
  final String synopsis;
  final String? rating;
  final int? votes;
  final String? duration;
  final String? quality;
  final String? resolution;
  final String? country;
  final String? year;
  final String? director;
  final List<String> cast;
  final String? release;
  final String? trailerUrl;
  final List<Lk21Genre> genres;
  final List<EpisodeDetails> episodeList;
  final List<String> embedUrls;
  final List<Lk21Server> servers;
  final List<Lk21Film> related;
  final String baseUrl;

  Lk21FilmDetail({
    this.filmId = '',
    required this.title,
    required this.poster,
    required this.synopsis,
    this.rating,
    this.votes,
    this.duration,
    this.quality,
    this.resolution,
    this.country,
    this.year,
    this.director,
    this.cast = const [],
    this.release,
    this.trailerUrl,
    this.genres = const [],
    this.episodeList = const [],
    this.embedUrls = const [],
    this.servers = const [],
    this.related = const [],
    this.baseUrl = '',
  });

  double? get ratingValue => lk21Double(rating);
}

class Lk21PagedResult {
  final List<Lk21Film> items;
  final bool hasNextPage;
  final int page;
  final int? lastPage;
  Lk21PagedResult({required this.items, required this.hasNextPage, this.page = 1, this.lastPage});

  Map<String, dynamic> toMap() => {
        'items': items.map((e) => e.toMap()).toList(),
        'hasNextPage': hasNextPage,
        'page': page,
        'lastPage': lastPage,
      };

  factory Lk21PagedResult.fromMap(Map<dynamic, dynamic> m) => Lk21PagedResult(
        items: m['items'] is List
            ? (m['items'] as List).whereType<Map>().map(Lk21Film.fromMap).where((e) => e.filmId.isNotEmpty).toList()
            : const [],
        hasNextPage: m['hasNextPage'] == true,
        page: lk21Int(m['page']) ?? 1,
        lastPage: lk21Int(m['lastPage']),
      );
}
