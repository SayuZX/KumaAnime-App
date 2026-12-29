import 'package:html/parser.dart' as html;
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/registry/metadataNormalizer.dart';
import 'package:kumaanime/core/database/types.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/requests/animeRequestModels.dart';
import 'package:kumaanime/features/content/content.dart';

final _invalidUrl = RegExp(r'[\s\\\x00-\x1f\x7f]');
final _controls = RegExp(r'[\x00-\x08\x0b\x0c\x0e-\x1f\x7f]');
final _spaces = RegExp(r'\s+');
final _hasText = RegExp(r'[\p{L}\p{N}]', unicode: true);

Uri? requestHttpsUri(String value) {
  if (value.isEmpty ||
      value.length > RequestLimits.url ||
      _invalidUrl.hasMatch(value)) {
    return null;
  }
  final uri = Uri.tryParse(value);
  if (uri == null ||
      !uri.isScheme('https') ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.authority.contains('@') ||
      uri.host.contains('%') ||
      uri.port > 65535)
    return null;
  return uri;
}

String _bounded(String raw, int limit) {
  final value = raw.replaceAll(_controls, '').trim();
  if (value.length <= limit) return value;
  final last = value.codeUnitAt(limit - 1);
  return value
      .substring(0, last >= 0xd800 && last <= 0xdbff ? limit - 1 : limit)
      .trimRight();
}

String _line(String? text) =>
    _bounded((text ?? '').replaceAll(_spaces, ' '), RequestLimits.shortText);
String _poster(String? raw) =>
    requestHttpsUri(raw?.trim() ?? '')?.toString() ?? '';
int _count(int? n) => RequestLimits.validCount(n) ? n! : 0;
int _year(int? n) => RequestLimits.validYear(n) ? n! : 0;

String _key(String value) =>
    value.trim().toLowerCase().replaceAll(_spaces, ' ');

/// Keep season, version, punctuation and non-Latin letters significant.
/// Fuzzy search relevance is never sufficient evidence of availability.
bool sameRequestTitle(String title, String candidate) =>
    _hasText.hasMatch(title) && _key(title) == _key(candidate);

RequestContentType? animeRequestType(String? format) =>
    switch (format?.toUpperCase()) {
      'MOVIE' => RequestContentType.animeMovie,
      'OVA' => RequestContentType.ova,
      'ONA' => RequestContentType.ona,
      'SPECIAL' || 'TV SPECIAL' => RequestContentType.special,
      'TV' || 'TV_SHORT' || 'TV SERIES' => RequestContentType.tv,
      _ => null,
    };

String _status(String? value) => switch (value?.toUpperCase()) {
  'ONGOING' || 'AIRING' || 'RELEASING' || 'CURRENTLY AIRING' => 'Airing',
  'COMPLETED' || 'RELEASED' || 'FINISHED' || 'FINISHED AIRING' => 'Finished',
  'UPCOMING' ||
  'UNRELEASED' ||
  'NOT_YET_RELEASED' ||
  'NOT YET AIRED' => 'Upcoming',
  _ => '',
};

final _clock = RegExp(r'^(\d{1,3}):([0-5]\d)(?::[0-5]\d)?$');
final _duration = RegExp(
  r'^(?:(\d+)\s*(?:h(?:ours?)?|jam)\s*)?(?:(\d+)\s*(?:m(?:in(?:ute)?s?)?|menit))?$',
  caseSensitive: false,
);
final _epCount = RegExp(r'^eps?\s*:?\s*(\d+)$', caseSensitive: false);

int _minutes(String? value) {
  final text = value?.trim() ?? '';
  final match = _clock.firstMatch(text) ?? _duration.firstMatch(text);
  if (match == null) return _count(int.tryParse(text));
  final hours = int.tryParse(match[1] ?? '') ?? 0;
  final minutes = int.tryParse(match[2] ?? '') ?? 0;
  return _count(hours * 60 + minutes);
}

bool hasFilmSource(Lk21Film film, Lk21FilmDetail detail) {
  if (film.filmId.isEmpty ||
      detail.filmId != film.filmId ||
      !sameRequestTitle(film.title, detail.title) ||
      !detail.episodeList.any((ep) => ep.episodeLink.trim().isNotEmpty))
    return false;
  final detailYear = MetadataNormalizer.extractYear(detail.year ?? '');
  if (film.year != null && detailYear != null && film.year != detailYear)
    return false;
  // A movie detail can contain a generated link to its own (empty) page.
  if (film.isSeries) {
    return detail.episodeList.any(
      (ep) =>
          Uri.tryParse(ep.episodeLink)?.pathSegments.contains('eps') == true,
    );
  }
  bool source(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('http') || uri.isScheme('https')))
      return false;
    return url != detail.trailerUrl &&
        uri.host != 'youtu.be' &&
        uri.host != 'youtube.com' &&
        !uri.host.endsWith('.youtube.com');
  }

  return detail.servers.any((s) => source(s.url)) ||
      detail.embedUrls.any(source);
}

/// A catalog result carries navigation identity separately from submitted data.
class RequestSuggestion {
  const RequestSuggestion(
    this.content, {
    this.item,
    this.film,
    this.track,
    this.anilistId,
    this.jikanHit,
    this.romaji = '',
  });

  final ContentRequest content;
  final ContentItem? item;
  final Lk21Film? film;
  final MusicTrack? track;
  final int? anilistId;
  final DatabaseSearchResult? jikanHit;
  final String romaji;

  factory RequestSuggestion.catalog(ContentItem item) {
    final category = RequestCategory.fromName(item.kind.name);
    final format = item.text('format').isEmpty
        ? item.text('mediaFormat')
        : item.text('format');
    final type = category == RequestCategory.anime
        ? animeRequestType(format) ?? RequestContentType.tv
        : RequestContentType.defaultFor(category);
    final alternate = [item.originalTitle, ...item.aliases]
        .where(
          (title) => title.isNotEmpty && !sameRequestTitle(item.title, title),
        )
        .firstOrNull;
    final creators = switch (item.kind) {
      ContentKind.movie => item.strings('directors'),
      _ when item.readable => item.authors,
      _ => item.studios,
    };
    return RequestSuggestion(
      ContentRequest(
        id: '',
        requesterId: '',
        category: category,
        type: type,
        title: _line(item.title),
        altTitle: _line(alternate),
        count: _count(
          item.readable
              ? item.chapterCount
              : item.kind == ContentKind.movie
              ? item.duration
              : item.episodeCount,
        ),
        year: RequestLimits.validYear(item.year, category: category)
            ? item.year
            : 0,
        genre: _line(item.genres.join(', ')),
        creator: _line(creators.join(', ')),
        poster: _poster(item.poster),
        synopsis: _bounded(item.synopsis, RequestLimits.synopsis),
        releaseStatus: _status(item.status),
      ),
      item: item,
    );
  }

  factory RequestSuggestion.anime(Map media) {
    final titles = media['title'] as Map;
    final romaji = _line(titles['romaji']);
    final native = _line(titles['native']);
    final english = _line(titles['english']);
    final title = english.isNotEmpty
        ? english
        : romaji.isNotEmpty
        ? romaji
        : native;
    final studios = media['studios']?['nodes'] as List? ?? const [];
    final description = media['description'] as String? ?? '';
    return RequestSuggestion(
      ContentRequest(
        id: '',
        requesterId: '',
        title: title,
        altTitle: native == title ? '' : native,
        type: animeRequestType(media['format']) ?? RequestContentType.tv,
        count: _count(media['episodes']),
        year: _year(media['startDate']?['year']),
        genre: _line((media['genres'] as List?)?.join(', ')),
        creator: _line(
          studios
              .whereType<Map>()
              .map((s) => s['name'])
              .whereType<String>()
              .join(', '),
        ),
        poster: _poster(media['coverImage']?['large']),
        synopsis: _bounded(
          html.parseFragment(description).text ?? '',
          RequestLimits.synopsis,
        ),
        releaseStatus: _status(media['status']),
      ),
      romaji: romaji,
      anilistId: media['id'],
    );
  }

  factory RequestSuggestion.jikan(
    DatabaseSearchResult hit, [
    DatabaseInfo? info,
  ]) {
    final title = hit.title;
    return RequestSuggestion(
      ContentRequest(
        id: '',
        requesterId: '',
        title: _line(title['english'] ?? title['romaji'] ?? title['native']),
        altTitle: _line(title['native']),
        poster: _poster(hit.cover),
        type:
            animeRequestType(info?.format ?? info?.type) ??
            RequestContentType.tv,
        count: _count(info?.episodes ?? hit.totalEpisodes),
        year: _year(MetadataNormalizer.extractYear(info?.aired['start'] ?? '')),
        genre: _line(info?.genres.join(', ')),
        creator: _line(info?.studios.whereType<String>().join(', ')),
        synopsis: _bounded(info?.synopsis ?? '', RequestLimits.synopsis),
        releaseStatus: _status(info?.status),
      ),
      romaji: _line(title['romaji']),
      jikanHit: hit,
    );
  }

  factory RequestSuggestion.video(Lk21Film film, [Lk21FilmDetail? detail]) {
    final series = film.isSeries;
    final year = _year(
      MetadataNormalizer.extractYear(detail?.year ?? detail?.release ?? '') ??
          film.year,
    );
    final genres = detail != null && detail.genres.isNotEmpty
        ? detail.genres.map((g) => g.title)
        : film.genres;
    final advertised = int.tryParse(
      _epCount.firstMatch(film.duration ?? '')?[1] ?? '',
    );
    final listed = detail?.episodeList
        .where((ep) => ep.episodeLink.contains('/eps/'))
        .length;
    final released = detail != null && hasFilmSource(film, detail);
    final runtime = _minutes(detail?.duration);
    final poster = _poster(detail?.poster);
    return RequestSuggestion(
      ContentRequest(
        id: '',
        requesterId: '',
        title: _line(film.title),
        category: series ? RequestCategory.series : RequestCategory.film,
        type: series ? RequestContentType.series : RequestContentType.movie,
        count: series
            ? _count(advertised ?? listed)
            : runtime > 0
            ? runtime
            : _minutes(film.duration),
        poster: poster.isEmpty ? _poster(film.poster) : poster,
        creator: _line(detail?.director),
        genre: _line(genres.join(', ')),
        year: year,
        synopsis: _bounded(detail?.synopsis ?? '', RequestLimits.synopsis),
        releaseStatus: year > DateTime.now().year
            ? 'Upcoming'
            : series
            ? (advertised != null && (listed ?? 0) < advertised ? 'Airing' : '')
            : released || year > 0 && year < DateTime.now().year
            ? 'Finished'
            : '',
      ),
      film: film,
    );
  }

  factory RequestSuggestion.music(
    MusicTrack track, [
    MusicRequestMetadata? metadata,
  ]) => RequestSuggestion(
    ContentRequest(
      id: '',
      requesterId: '',
      title: _line(track.title),
      category: RequestCategory.music,
      type: RequestContentType.music,
      creator: _line(track.artist),
      poster: _poster(track.art),
      count: _count(track.seconds),
      genre: _line(metadata?.genre),
      year: _year(metadata?.releaseYear),
      synopsis: _bounded(metadata?.description ?? '', RequestLimits.synopsis),
      releaseStatus: 'Finished',
    ),
    track: track,
  );

  bool hasTitle(String title) =>
      sameRequestTitle(title, content.title) ||
      sameRequestTitle(title, content.altTitle) ||
      sameRequestTitle(title, romaji) ||
      (item?.aliases.any((alias) => sameRequestTitle(title, alias)) ?? false);

  bool matches(ContentRequest request) {
    if (content.category != request.category ||
        content.type != request.type ||
        request.year > 0 && content.year > 0 && request.year != content.year)
      return false;
    final title = request.title;
    if (item != null) {
      return hasTitle(title) &&
          (request.creator.isEmpty ||
              content.creator.isEmpty ||
              sameRequestTitle(request.creator, content.creator));
    }
    if (track != null) {
      return sameRequestTitle(title, track!.title) &&
          (request.creator.isEmpty ||
              sameRequestTitle(request.creator, track!.artist)) &&
          (request.count == 0 || request.count == track!.seconds);
    }
    if (film != null) {
      return sameRequestTitle(title, film!.title) &&
          (request.creator.isEmpty ||
              content.creator.isEmpty ||
              sameRequestTitle(request.creator, content.creator));
    }
    return hasTitle(title);
  }
}
