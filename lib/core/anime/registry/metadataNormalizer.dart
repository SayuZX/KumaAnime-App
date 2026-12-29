import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';

/// Shared title normalization, quality scoring, Indonesian subtitle detection,
/// and cross-source deduplication helpers for anime and movie scraping.
class MetadataNormalizer {
  MetadataNormalizer._();

  static final RegExp _noiseSuffix = RegExp(
    r'\b(sub(?:title)?\s*indo(?:nesia)?|sub\s*eng(?:lish)?|batch|bd|uncensored|bluray|web-?dl|hdrip|hdcam|camrip|nonton\s+film|streaming)\b',
    caseSensitive: false,
  );
  static final RegExp _yearPattern = RegExp(r'\b(19\d{2}|20\d{2})\b');
  static final RegExp _qualityResPattern = RegExp(r'(\d{3,4})\s*p', caseSensitive: false);
  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _nonAlnum = RegExp(r'[^a-z0-9\s]');
  static final RegExp _ampersand = RegExp(r'&amp;', caseSensitive: false);
  static final RegExp _apostrophe = RegExp(r'&#8217;|&#x27;|&apos;', caseSensitive: false);
  static final RegExp _quote = RegExp(r'&quot;', caseSensitive: false);
  static final RegExp _titlePrefix = RegExp(r'^\s*nonton\s+(film|anime|series)\s+', caseSensitive: false);
  static final RegExp _subtitleSuffix = RegExp(r'\s*sub(?:title)?\s+indo(?:nesia)?\s*$', caseSensitive: false);
  static final RegExp _parenthesizedYear = RegExp(r'\(\d{4}\)');
  static final RegExp _indonesianCode = RegExp(r'(^|[_\-./\s])(id|ind)([_\-./\s]|$)');

  /// Cleans scraped display titles (strips site SEO prefixes/suffixes, collapses spaces).
  static String cleanTitle(String raw) {
    final decoded = raw.contains('&')
        ? raw
            .replaceAll(_ampersand, '&')
            .replaceAll('&#038;', '&')
            .replaceAll(_apostrophe, "'")
            .replaceAll(_quote, '"')
        : raw;
    final out = decoded
        .replaceAll(_titlePrefix, '')
        .replaceAll(_subtitleSuffix, '')
        .replaceAll(_whitespace, ' ')
        .trim();
    return out.isEmpty ? raw.trim() : out;
  }

  /// Canonical deduplication key for cross-provider title matching.
  static String canonicalKey(String title, {int? year}) {
    var cleaned = cleanTitle(title)
        .toLowerCase()
        .replaceAll(_parenthesizedYear, ' ')
        .replaceAll(_noiseSuffix, ' ')
        .replaceAll(_nonAlnum, ' ');
    final useYear = year != null && year >= 1900 && year <= 2100;
    if (useYear) cleaned = cleaned.replaceAll(RegExp('\\b$year\\b'), ' ');
    cleaned = cleaned.replaceAll(_whitespace, ' ').trim();
    return useYear ? '$cleaned::$year' : cleaned;
  }

  /// Extracts a plausible 4-digit release year from a title string.
  static int? extractYear(String input) {
    final match = _yearPattern.firstMatch(input);
    if (match == null) return null;
    final parsed = int.tryParse(match.group(1)!);
    if (parsed == null || parsed < 1900 || parsed > 2100) return null;
    return parsed;
  }

  /// Numeric resolution rank for sorting streams best-first.
  static int qualityScore(String quality) {
    final lower = quality.toLowerCase();
    if (lower.contains('2160') || lower.contains('4k') || lower.contains('uhd')) {
      return 2160;
    }
    final m = _qualityResPattern.firstMatch(lower);
    if (m != null) {
      return int.tryParse(m.group(1)!) ?? 720;
    }
    if (lower.contains('multi') || lower.contains('auto') || lower.contains('hls')) {
      return 900;
    }
    if (lower.contains('fhd') || lower.contains('bluray')) return 1080;
    if (lower.contains('hd')) return 720;
    if (lower.contains('sd')) return 480;
    return 500;
  }

  /// Returns true if the subtitle metadata/url looks like Indonesian subtitles.
  static bool isIndonesianSubtitle(String? labelOrUrl) {
    if (labelOrUrl == null || labelOrUrl.trim().isEmpty) return false;
    final lower = labelOrUrl.toLowerCase();
    return lower.contains('indo') ||
        lower.contains('bahasa') ||
        _indonesianCode.hasMatch(lower);
  }

  /// Deduplicates and ranks [VideoStream]s by normalized URL/server/quality,
  /// prioritizing primary (non-backup), higher resolution, and streams with
  /// Indonesian/available subtitles.
  static List<VideoStream> normalizeAndDeduplicateStreams(
    Iterable<VideoStream> streams,
  ) {
    final seenUrls = <String>{};
    final seenKeys = <String>{};
    final out = <VideoStream>[];

    for (final s in streams) {
      final url = s.url.trim();
      if (url.isEmpty) continue;
      if (!seenUrls.add(url)) continue;
      if (!seenKeys.add(s.dedupKey)) continue;
      out.add(s);
    }

    out.sort((a, b) {
      if (a.backup != b.backup) return a.backup ? 1 : -1;
      final subA = a.subtitle != null && a.subtitle!.trim().isNotEmpty ? 1 : 0;
      final subB = b.subtitle != null && b.subtitle!.trim().isNotEmpty ? 1 : 0;
      if (subA != subB) return subB.compareTo(subA);
      final indoA = isIndonesianSubtitle(a.subtitle) ? 1 : 0;
      final indoB = isIndonesianSubtitle(b.subtitle) ? 1 : 0;
      if (indoA != indoB) return indoB.compareTo(indoA);
      return qualityScore(b.quality).compareTo(qualityScore(a.quality));
    });

    return out;
  }

  /// Cross-provider deduplication for [Lk21Film] lists, merging richer metadata
  /// (poster, rating, year, quality, genres) from duplicate entries across sources.
  static List<Lk21Film> deduplicateAndMergeFilms(Iterable<Lk21Film> films) {
    final indexByKey = <String, int>{};
    final merged = <Lk21Film>[];

    for (final film in films) {
      final clean = cleanTitle(film.title);
      final year = film.year ?? extractYear(film.title);
      final key = canonicalKey(clean, year: year);
      final existingIdx = indexByKey[key];

      if (existingIdx == null) {
        final normalized = Lk21Film(
          filmId: film.filmId,
          title: clean,
          poster: film.poster.trim(),
          quality: film.quality,
          rating: film.rating,
          year: year,
          duration: film.duration,
          genres: film.genres,
          type: film.type,
          source: film.source,
        );
        final idx = merged.length;
        merged.add(normalized);
        if (key.isNotEmpty) indexByKey[key] = idx;
        if (year != null) {
          final fallbackKey = canonicalKey(clean);
          if (fallbackKey.isNotEmpty) indexByKey.putIfAbsent(fallbackKey, () => idx);
        }
      } else {
        final cur = merged[existingIdx];
        final combinedGenres = <String>{...cur.genres, ...film.genres}.toList();
        merged[existingIdx] = Lk21Film(
          filmId: cur.filmId,
          title: cur.title.length >= clean.length ? cur.title : clean,
          poster: cur.poster.isNotEmpty ? cur.poster : film.poster.trim(),
          quality: (cur.quality?.isNotEmpty ?? false) ? cur.quality : film.quality,
          rating: cur.rating ?? film.rating,
          year: cur.year ?? year,
          duration: (cur.duration?.isNotEmpty ?? false) ? cur.duration : film.duration,
          genres: combinedGenres,
          type: cur.type,
          source: cur.source,
        );
      }
    }

    return merged;
  }

  /// Cross-provider deduplication for [SubIndoAnime] lists, preserving best poster/score.
  static List<SubIndoAnime> deduplicateAnime(Iterable<SubIndoAnime> items) {
    final indexByKey = <String, int>{};
    final out = <SubIndoAnime>[];

    for (final item in items) {
      final clean = cleanTitle(item.title);
      final key = canonicalKey(clean);
      final existingIdx = indexByKey[key];
      if (existingIdx == null) {
        final idx = out.length;
        out.add(SubIndoAnime(
          animeId: item.animeId,
          title: clean,
          poster: item.poster.trim(),
          episodes: item.episodes,
          score: item.score,
          status: item.status,
          releaseDay: item.releaseDay,
          genres: item.genres,
        ));
        if (key.isNotEmpty) indexByKey[key] = idx;
      } else {
        final cur = out[existingIdx];
        out[existingIdx] = SubIndoAnime(
          animeId: cur.animeId,
          title: cur.title,
          poster: cur.poster.isNotEmpty ? cur.poster : item.poster.trim(),
          episodes: cur.episodes ?? item.episodes,
          score: cur.score ?? item.score,
          status: cur.status ?? item.status,
          releaseDay: cur.releaseDay ?? item.releaseDay,
          genres: cur.genres.isNotEmpty ? cur.genres : item.genres,
        );
      }
    }

    return out;
  }
}
