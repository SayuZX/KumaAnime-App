import 'dart:async';
import 'dart:convert';

import 'package:hive/hive.dart';
import 'package:kumaanime/core/anime/providers/archiveCinema.dart';
import 'package:kumaanime/core/anime/providers/cyberfort.dart';
import 'package:kumaanime/core/anime/providers/cyberfortTypes.dart';
import 'package:kumaanime/core/anime/providers/lk21.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/pencuriMovie.dart';
import 'package:kumaanime/core/anime/providers/pencuriTypes.dart';
import 'package:kumaanime/core/anime/providers/posterLookup.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/registry.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

enum FilmSection { featured, latest, popular, rating, release }

extension FilmSectionX on FilmSection {
  Lk21Category get category => switch (this) {
    FilmSection.featured => Lk21Category.featured,
    FilmSection.latest => Lk21Category.latest,
    FilmSection.popular => Lk21Category.popular,
    FilmSection.rating => Lk21Category.rating,
    FilmSection.release => Lk21Category.release,
  };

  PencuriCategory get pencuriCategory => switch (this) {
    FilmSection.featured => PencuriCategory.topImdb,
    FilmSection.latest || FilmSection.release => PencuriCategory.movies,
    FilmSection.popular => PencuriCategory.mostViewed,
    FilmSection.rating => PencuriCategory.mostRating,
  };

  CyberfortCategory get cyberfortCategory => switch (this) {
    FilmSection.featured => CyberfortCategory.featured,
    FilmSection.latest => CyberfortCategory.latest,
    FilmSection.popular => CyberfortCategory.popular,
    FilmSection.rating => CyberfortCategory.rating,
    FilmSection.release => CyberfortCategory.release,
  };

  ArchiveCategory get archiveCategory => switch (this) {
    FilmSection.featured => ArchiveCategory.featured,
    FilmSection.latest => ArchiveCategory.latest,
    FilmSection.popular => ArchiveCategory.popular,
    FilmSection.rating => ArchiveCategory.rating,
    FilmSection.release => ArchiveCategory.release,
  };
}

enum FilmSource { lk21, pencuri, cyberfort, archive }
class FilmSourceUnavailableException implements Exception {
  final List<Object> causes;

  const FilmSourceUnavailableException(this.causes);

  @override
  String toString() =>
      'FilmSourceUnavailableException(${causes.map((e) => e.toString()).join('; ')})';
}


typedef _PageLookup = Future<Lk21PagedResult> Function(String, {int page});
typedef _CatalogSource = ({
  FilmSource id,
  Future<Lk21PagedResult> Function(FilmSection, int) section,
  Future<List<Lk21Genre>> Function() genres,
  _PageLookup genre,
  _PageLookup? country,
  _PageLookup search,
});

class _Attempt<T> {
  final T? value;
  final Object? error;

  const _Attempt.ok(this.value) : error = null;
  const _Attempt.fail(this.error) : value = null;

  bool get ok => error == null;
}

class FilmRepository {
  FilmRepository._();

  static final FilmRepository instance = FilmRepository._();

  final Lk21Provider _lk21 = Lk21Provider();
  final PencuriMovieProvider _pencuri = PencuriMovieProvider();
  final CyberfortProvider _cyberfort = CyberfortProvider();
  final ArchiveCinemaProvider _archive = ArchiveCinemaProvider();
  final ConcurrencyLimiter _limiter = ConcurrencyLimiter(maxConcurrent: 3);
  final ProviderHealthMonitor _health = ProviderHealthMonitor.instance;
  final _firstPages = <(FilmSection, FilmSource?), Future<Lk21PagedResult>>{};

  // Catalog interleaving puts archive before cyberfort. Playback fallback has
  // its own order (FilmSource.values) and must not depend on this list.
  late final List<_CatalogSource> _catalog = [
    (
      id: FilmSource.lk21,
      section: (s, page) => _lk21.getCategory(s.category, page: page),
      genres: _lk21.getFilmGenres,
      genre: _lk21.getFilmsByGenre,
      country: _lk21.getByCountry,
      search: _lk21.searchFilms,
    ),
    (
      id: FilmSource.pencuri,
      section: (s, page) => _pencuri.getCategory(s.pencuriCategory, page: page),
      genres: _pencuri.getFilmGenres,
      genre: _pencuri.getFilmsByGenre,
      country: _pencuri.getByCountry,
      search: _pencuri.searchFilms,
    ),
    (
      id: FilmSource.archive,
      section: (s, page) => _archive.getCategory(s.archiveCategory, page: page),
      genres: _archive.getFilmGenres,
      genre: _archive.getFilmsByGenre,
      country: null,
      search: _archive.searchFilms,
    ),
    (
      id: FilmSource.cyberfort,
      section: (s, page) => _cyberfort.getCategory(s.cyberfortCategory, page: page),
      genres: _cyberfort.getFilmGenres,
      genre: _cyberfort.getFilmsByGenre,
      country: _cyberfort.getByCountry,
      search: _cyberfort.searchFilms,
    ),
  ];

  static String _cacheKey(FilmSection section) => 'film_cache_v3_${section.name}';

  static FilmSource sourceOf(Lk21Film film) {
    if (film.isPencuri) return FilmSource.pencuri;
    if (film.isCyberfort) return FilmSource.cyberfort;
    if (film.isArchive || film.filmId.startsWith('archive:')) {
      return FilmSource.archive;
    }
    return FilmSource.lk21;
  }

  static FilmSource sourceOfDetail(Lk21FilmDetail detail) {
    final base = detail.baseUrl.toLowerCase();
    if (base.contains('pencuri')) return FilmSource.pencuri;
    if (base.contains('cyberfort')) return FilmSource.cyberfort;
    if (base.contains('archive.org') || detail.filmId.startsWith('archive:')) {
      return FilmSource.archive;
    }
    return FilmSource.lk21;
  }

  static bool isNotFound(Object error) =>
      (error is Lk21Exception && error.kind == Lk21ErrorKind.notFound) ||
      (error is PencuriException && error.kind == PencuriErrorKind.notFound) ||
      (error is CyberfortException && error.kind == CyberfortErrorKind.notFound);
  static bool isSourceUnavailable(Object? error) {
    if (error is FilmSourceUnavailableException) return true;
    if (error is Lk21Exception) return error.retryable || error.kind == Lk21ErrorKind.blocked;
    if (error is PencuriException) return error.retryable || error.kind == PencuriErrorKind.blocked;
    if (error is CyberfortException) {
      return error.retryable || error.kind == CyberfortErrorKind.blocked;
    }
    return false;
  }


  Future<List<_Attempt<T>>> _request<T>(
    FilmSource? onlySource,
    String label,
    Future<T> Function(_CatalogSource) fetch,
  ) => Future.wait([
    for (final source in _catalog)
      if (onlySource == null
          ? !_health.isCircuitOpen(source.id.name)
          : onlySource == source.id)
        _attempt(source.id, label, () => fetch(source)),
  ]);

  Future<_Attempt<T>> _attempt<T>(
    FilmSource source,
    String label,
    Future<T> Function() run,
  ) {
    final providerKey = source.name;
    return _limiter.run(() async {
      try {
        final value = await _health.track(providerKey, run);
        return _Attempt.ok(value);
      } catch (e) {
        Logs.app.log('<FILM-REPO> $providerKey $label failed: $e');
        return _Attempt.fail(e);
      }
    });
  }

  static String _titleKey(String title) => title
      .toLowerCase()
      .replaceAll(RegExp(r'\(.*?\)'), ' ')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim();

  Lk21Film _withPoster(Lk21Film f, String poster) => Lk21Film(
        filmId: f.filmId,
        title: f.title,
        poster: poster,
        quality: f.quality,
        rating: f.rating,
        year: f.year,
        duration: f.duration,
        genres: f.genres,
        type: f.type,
        source: f.source,
      );

  Future<Lk21PagedResult> _fillArtwork(Lk21PagedResult result) async {
    final missing = [for (final f in result.items) if (f.poster.trim().isEmpty) f.title];
    if (missing.isEmpty) return result;
    try {
      final covers = await PosterLookup.instance
          .covers(missing)
          .timeout(const Duration(seconds: 16));
      if (covers.isEmpty) return result;
      final items = result.items.map((f) {
        if (f.poster.trim().isNotEmpty) return f;
        final url = covers[f.title];
        return url == null ? f : _withPoster(f, url);
      }).toList();
      return Lk21PagedResult(
        items: items,
        hasNextPage: result.hasNextPage,
        page: result.page,
        lastPage: result.lastPage,
      );
    } catch (e) {
      Logs.app.log('<FILM-REPO> artwork fill failed: $e');
      return result;
    }
  }

  List<Lk21Film> _borrowPosters(List<Lk21Film> films) {
    if (!films.any((f) => f.poster.trim().isEmpty)) return films;
    final donors = <String, String>{};
    for (final f in films) {
      if (f.poster.trim().isEmpty) continue;
      final key = _titleKey(f.title);
      if (key.length < 3) continue;
      donors.putIfAbsent(key, () => f.poster);
    }
    if (donors.isEmpty) return films;
    return films.map((f) {
      if (f.poster.trim().isNotEmpty) return f;
      final donor = donors[_titleKey(f.title)];
      return donor == null ? f : _withPoster(f, donor);
    }).toList();
  }

  Lk21PagedResult _interleave(int page, List<Lk21PagedResult> results) {
    final seen = <String>{};
    final merged = <Lk21Film>[];
    final longest = results.fold<int>(0, (m, r) => r.items.length > m ? r.items.length : m);
    for (var i = 0; i < longest; i++) {
      for (final r in results) {
        if (i >= r.items.length) continue;
        final f = r.items[i];
        if (seen.add(f.filmId)) merged.add(f);
      }
    }
    final hasNext = results.any((r) => r.hasNextPage);
    final lastPages = results.map((r) => r.lastPage).whereType<int>();
    final lastPage = lastPages.isEmpty ? null : lastPages.reduce((a, b) => a > b ? a : b);
    final deduped = MetadataNormalizer.deduplicateAndMergeFilms(_borrowPosters(merged));
    return Lk21PagedResult(items: deduped, hasNextPage: hasNext, page: page, lastPage: lastPage);
  }

  Future<Lk21PagedResult> _combine(
    int page,
    List<_Attempt<Lk21PagedResult>> attempts, {
    bool filtered = false,
  }) async {
    final results = <Lk21PagedResult>[];
    final failures = <Object>[];
    for (final attempt in attempts) {
      if (attempt.ok) {
        results.add(attempt.value!);
      } else if (!isNotFound(attempt.error!)) {
        failures.add(attempt.error!);
      }
    }
    if (failures.isNotEmpty && results.every((r) => r.items.isEmpty)) {
      throw FilmSourceUnavailableException(failures);
    }
    if (results.isEmpty) {
      if (!filtered) throw attempts.first.error!;
      return Lk21PagedResult(
        items: const [],
        hasNextPage: false,
        page: page,
        lastPage: page - 1,
      );
    }
    return _fillArtwork(_interleave(page, results));
  }

  Future<Lk21PagedResult> fetch(
    FilmSection section, {
    int page = 1,
    FilmSource? onlySource,
  }) {
    if (page != 1) return _fetchSection(section, page, onlySource);
    final key = (section, onlySource);
    return _firstPages.putIfAbsent(key, () {
      return _fetchSection(section, page, onlySource).whenComplete(() {
        _firstPages.remove(key);
      });
    });
  }

  Future<Lk21PagedResult> _fetchSection(
    FilmSection section,
    int page,
    FilmSource? onlySource,
  ) async {
    final attempts = await _request(
      onlySource,
      '${section.name} p$page',
      (source) => source.section(section, page),
    );
    final result = await _combine(page, attempts);
    if (page == 1 && result.items.isNotEmpty) await _write(section, result);
    return result;
  }

  Future<Lk21PagedResult> fetchGenre(
    String genreId, {
    int page = 1,
    FilmSource? onlySource,
  }) async {
    final attempts = await _request(
      onlySource,
      'genre $genreId p$page',
      (source) => source.genre(genreId, page: page),
    );
    return _combine(page, attempts, filtered: true);
  }

  Future<Lk21PagedResult> fetchCountry(
    String countryId, {
    int page = 1,
    FilmSource? onlySource,
  }) async {
    // Country lookups deliberately bypass the listing circuit breaker.
    final attempts = await Future.wait([
      for (final source in _catalog)
        if (onlySource == null || onlySource == source.id)
          if (source.country case final lookup?)
            _attempt(source.id, 'country $countryId p$page',
                () => lookup(countryId, page: page)),
    ]);
    return _combine(page, attempts, filtered: true);
  }

  Future<List<Lk21Genre>> countries() async {
    final attempt = await _attempt(
      FilmSource.cyberfort, 'countries', _cyberfort.getCountries,
    );
    if (!attempt.ok) throw attempt.error!;
    return attempt.value!;
  }

  Future<Lk21PagedResult> search(
    String query, {
    int page = 1,
    FilmSource? onlySource,
  }) async {
    final attempts = await _request(
      onlySource,
      'search p$page',
      (source) => source.search(query, page: page),
    );
    return _combine(page, attempts);
  }

  Future<Lk21FilmDetail> _detailArtwork(Lk21FilmDetail detail) async {
    if (detail.poster.trim().isNotEmpty || detail.title.trim().isEmpty) return detail;
    try {
      final covers = await PosterLookup.instance
          .covers([detail.title])
          .timeout(const Duration(seconds: 14));
      final url = covers[detail.title];
      if (url == null) return detail;
      return Lk21FilmDetail(
        filmId: detail.filmId,
        title: detail.title,
        poster: url,
        synopsis: detail.synopsis,
        rating: detail.rating,
        votes: detail.votes,
        duration: detail.duration,
        quality: detail.quality,
        resolution: detail.resolution,
        country: detail.country,
        year: detail.year,
        director: detail.director,
        cast: detail.cast,
        release: detail.release,
        trailerUrl: detail.trailerUrl,
        genres: detail.genres,
        episodeList: detail.episodeList,
        embedUrls: detail.embedUrls,
        servers: detail.servers,
        related: detail.related,
        baseUrl: detail.baseUrl,
      );
    } catch (e) {
      Logs.app.log('<FILM-REPO> detail artwork fill failed: $e');
      return detail;
    }
  }

  Future<Lk21FilmDetail> detail(String filmId, {FilmSource? sourceHint}) async {
    if (sourceHint == FilmSource.archive || filmId.startsWith('archive:')) {
      return _detailArtwork(await _archive.getFilmDetail(filmId));
    }
    if (sourceHint == FilmSource.pencuri) return _detailArtwork(await _pencuri.getFilmDetail(filmId));
    if (sourceHint == FilmSource.lk21) return _detailArtwork(await _lk21.getFilmDetail(filmId));
    if (sourceHint == FilmSource.cyberfort) return _detailArtwork(await _cyberfort.getFilmDetail(filmId));
    final lk = await _attempt(FilmSource.lk21, 'detail $filmId', () => _lk21.getFilmDetail(filmId));
    if (lk.ok) return _detailArtwork(lk.value!);
    final pc = await _attempt(FilmSource.pencuri, 'detail $filmId', () => _pencuri.getFilmDetail(filmId));
    if (pc.ok) return _detailArtwork(pc.value!);
    final cf = await _attempt(FilmSource.cyberfort, 'detail $filmId', () => _cyberfort.getFilmDetail(filmId));
    if (cf.ok) return _detailArtwork(cf.value!);
    throw isNotFound(lk.error!) ? (isNotFound(pc.error!) ? cf.error! : pc.error!) : lk.error!;
  }

  double _titleSim(String a, String b) {
    String norm(String s) => s.toLowerCase().replaceAll(RegExp(r'[^a-z0-9\s]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    final al = norm(a);
    final bl = norm(b);
    if (al.isEmpty || bl.isEmpty) return 0;
    if (al == bl) return 1.0;
    final aWords = al.split(' ').where((w) => w.length > 1).toSet();
    final bWords = bl.split(' ').where((w) => w.length > 1).toSet();
    if (aWords.isEmpty || bWords.isEmpty) return 0;
    final union = aWords.union(bWords).length;
    return union == 0 ? 0 : aWords.intersection(bWords).length / union;
  }

  Lk21Film? _bestTwinMatch(Lk21FilmDetail detail, List<Lk21Film> items) {
    final title = detail.title.trim();
    final year = int.tryParse(detail.year ?? '');
    Lk21Film? best;
    var bestScore = 0.0;
    for (final f in items) {
      var score = _titleSim(title, f.title);
      if (year != null && f.year != null) score += f.year == year ? 0.2 : -0.3;
      if (score > bestScore) {
        bestScore = score;
        best = f;
      }
    }
    return bestScore >= 0.78 ? best : null;
  }

  Future<void> _tryFallbackSource(
    FilmSource fallbackSource,
    Lk21FilmDetail detail,
    void Function(List<VideoStream>) emit,
  ) async {
    final title = detail.title.trim();
    if (title.length < 2) return;
    try {
      final searchRes = switch (fallbackSource) {
        FilmSource.lk21 => await _lk21.searchFilms(title).timeout(const Duration(seconds: 12)),
        FilmSource.pencuri => await _pencuri.searchFilms(title).timeout(const Duration(seconds: 12)),
        FilmSource.archive => await _archive.searchFilms(title).timeout(const Duration(seconds: 12)),
        FilmSource.cyberfort => await _cyberfort.searchFilms(title).timeout(const Duration(seconds: 14)),
      };
      final twin = _bestTwinMatch(detail, searchRes.items);
      if (twin == null) return;
      Logs.app.log('<FILM-REPO> trying ${fallbackSource.name} fallback twin ${twin.filmId}');
      final d = switch (fallbackSource) {
        FilmSource.lk21 => await _lk21.getFilmDetail(twin.filmId).timeout(const Duration(seconds: 15)),
        FilmSource.pencuri => await _pencuri.getFilmDetail(twin.filmId).timeout(const Duration(seconds: 15)),
        FilmSource.archive => await _archive.getFilmDetail(twin.filmId).timeout(const Duration(seconds: 15)),
        FilmSource.cyberfort => await _cyberfort.getFilmDetail(twin.filmId).timeout(const Duration(seconds: 18)),
      };
      if (d.episodeList.isEmpty) return;
      final ep = d.episodeList.first;
      switch (fallbackSource) {
        case FilmSource.lk21:
          await _lk21
              .getStreams(ep.episodeLink, (l, _) => emit(l), metadata: ep.metadata)
              .timeout(const Duration(seconds: 35));
        case FilmSource.pencuri:
          await _pencuri
              .getStreams(ep.episodeLink, (l, _) => emit(l), metadata: ep.metadata)
              .timeout(const Duration(seconds: 40));
        case FilmSource.archive:
          await _archive
              .getStreams(ep.episodeLink, (l, _) => emit(l), metadata: ep.metadata)
              .timeout(const Duration(seconds: 25));
        case FilmSource.cyberfort:
          await _cyberfort
              .getStreams(ep.episodeLink, (l, _) => emit(l), metadata: ep.metadata)
              .timeout(const Duration(seconds: 40));
      }
    } catch (e) {
      Logs.app.log('<FILM-REPO> ${fallbackSource.name} fallback failed: $e');
    }
  }

  Future<void> getStreamsForDetail(
    Lk21FilmDetail detail,
    String episodeLink,
    void Function(List<VideoStream>, bool) update, {
    String? metadata,
    Lk21Server? onlyServer,
  }) async {
    final source = sourceOfDetail(detail);
    final isPencuri = source == FilmSource.pencuri;
    final isCyberfort = source == FilmSource.cyberfort;
    final isArchive = source == FilmSource.archive;
    final seenUrls = <String>{};
    var produced = false;
    Object? primaryError;

    void emit(List<VideoStream> list) {
      final ranked = MetadataNormalizer.normalizeAndDeduplicateStreams(list);
      final fresh = ranked.where((s) => seenUrls.add(s.url)).toList();
      if (fresh.isEmpty) return;
      produced = true;
      update(fresh, false);
    }

    String metaFor(Lk21Server only) {
      if (isPencuri) return _pencuri.streamMetadataFor(detail, only: only);
      if (isCyberfort) return _cyberfort.streamMetadataFor(detail, only: only);
      if (isArchive) return _archive.streamMetadataFor(detail, only: only);
      return _lk21.streamMetadataFor(detail, only: only);
    }

    final meta = onlyServer != null ? metaFor(onlyServer) : metadata;

    try {
      if (isPencuri) {
        await _pencuri
            .getStreams(episodeLink, (l, _) => emit(l), metadata: meta)
            .timeout(const Duration(seconds: 60));
      } else if (isCyberfort) {
        await _cyberfort
            .getStreams(episodeLink, (l, _) => emit(l), metadata: meta)
            .timeout(const Duration(seconds: 60));
      } else if (isArchive) {
        await _archive
            .getStreams(episodeLink, (l, _) => emit(l), metadata: meta)
            .timeout(const Duration(seconds: 25));
      } else {
        await _lk21
            .getStreams(episodeLink, (l, _) => emit(l), metadata: meta)
            .timeout(const Duration(seconds: 40));
      }
    } catch (e) {
      primaryError = e;
      Logs.app.log('<FILM-REPO> ${source.name} streams failed for ${detail.filmId}: $e');
    }

    if (!produced && onlyServer == null) {
      final fallbacks = FilmSource.values.where((s) => s != source).toList();
      for (final fb in fallbacks) {
        if (produced) break;
        await _tryFallbackSource(fb, detail, emit);
      }
    }

    update([], true);
    if (!produced) {
      throw primaryError ?? Exception('no playable stream');
    }
  }

  Future<List<Lk21Genre>> genres({FilmSource? onlySource}) async {
    final attempts = await _request(onlySource, 'genres', (source) => source.genres());
    if (!attempts.any((a) => a.ok)) throw attempts.first.error!;
    final seen = <String>{};
    final merged = <Lk21Genre>[];
    for (final a in attempts) {
      if (!a.ok) continue;
      for (final g in a.value!) {
        if (seen.add(g.genreId.toLowerCase())) merged.add(g);
      }
    }
    return merged;
  }

  Future<void> _write(FilmSection section, Lk21PagedResult result) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      await box.put(_cacheKey(section), jsonEncode(result.toMap()));
    } catch (e) {
      Logs.app.log('<FILM-REPO> cache write failed: $e');
    }
  }

  Future<Lk21PagedResult?> cached(FilmSection section) async {
    try {
      final box = await Hive.openBox(HiveBox.misc.boxName);
      final String? raw = box.get(_cacheKey(section));
      if (raw == null || raw.isEmpty) return null;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final result = Lk21PagedResult.fromMap(decoded);
      return result.items.isEmpty ? null : result;
    } catch (_) {
      return null;
    }
  }

  PencuriMovieProvider get pencuriProvider => _pencuri;
  Lk21Provider get lk21Provider => _lk21;
  CyberfortProvider get cyberfortProvider => _cyberfort;
  ArchiveCinemaProvider get archiveProvider => _archive;
}
