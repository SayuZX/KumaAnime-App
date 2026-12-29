import 'dart:convert';

import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/core/anime/providers/streamResilience.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/metadataNormalizer.dart';
import 'package:kumaanime/core/app/logging.dart';

enum ArchiveCategory { featured, latest, popular, rating, release }

/// Live, open public-domain feature film provider powered by Internet Archive
/// (`archive.org`). Delivers stable direct MP4 streams, SRT/VTT subtitles, and
/// full metadata without WAF/Cloudflare issues.
class ArchiveCinemaProvider extends AnimeProvider {
  static const String sourceId = 'archive';
  static const String baseUrl = 'https://archive.org';

  String get playerSourceId => 'archive_inbuilt';

  @override
  String get providerName => 'Archive Cinema';

  static const _headers = {
    'User-Agent': StreamResilience.defaultUserAgent,
    'Accept': 'application/json',
  };

  static const _curatedQuery =
      'mediatype:movies AND (collection:feature_films OR collection:sci_fi_horror OR collection:film_noir OR collection:comedy_films OR collection:classic_cinema) '
      'AND format:"MPEG4" '
      'AND -subject:(adult OR erotic OR porn OR sex OR xxx) '
      'AND -title:(sex OR porn OR adult OR xxx)';

  static const Map<String, String> _genreMap = {
    'sci-fi': 'sci-fi OR science fiction',
    'horror': 'horror',
    'comedy': 'comedy',
    'drama': 'drama',
    'action': 'action OR adventure',
    'thriller': 'thriller OR mystery OR noir',
    'romance': 'romance',
    'animation': 'animation OR cartoon',
    'documentary': 'documentary',
    'crime': 'crime OR detective',
  };

  String _sortFor(ArchiveCategory category) => switch (category) {
        ArchiveCategory.featured => 'downloads desc',
        ArchiveCategory.popular => 'week desc',
        ArchiveCategory.rating => 'avg_rating desc',
        ArchiveCategory.latest => 'addeddate desc',
        ArchiveCategory.release => 'year desc',
      };

  Future<Lk21PagedResult> getCategory(
    ArchiveCategory category, {
    int page = 1,
    int rows = 20,
  }) async {
    return _advancedSearch(
      query: _curatedQuery,
      sort: _sortFor(category),
      page: page,
      rows: rows,
    );
  }

  Future<Lk21PagedResult> searchFilms(String query, {int page = 1}) async {
    final q = query.trim().replaceAll('"', '');
    if (q.isEmpty) {
      return Lk21PagedResult(items: const [], hasNextPage: false, page: page);
    }
    final combined = '($_curatedQuery) AND (title:("$q") OR description:("$q"))';
    return _advancedSearch(
      query: combined,
      sort: 'downloads desc',
      page: page,
      rows: 20,
    );
  }

  Future<Lk21PagedResult> getFilmsByGenre(String genreId, {int page = 1}) async {
    final g = genreId.trim().toLowerCase();
    final expr = _genreMap[g] ?? g.replaceAll('"', '');
    final combined = '($_curatedQuery) AND subject:($expr)';
    return _advancedSearch(
      query: combined,
      sort: 'downloads desc',
      page: page,
      rows: 20,
    );
  }

  Future<List<Lk21Genre>> getFilmGenres() async {
    return _genreMap.keys
        .map((k) => Lk21Genre(
              title: k[0].toUpperCase() + k.substring(1),
              genreId: k,
            ))
        .toList(growable: false);
  }

  Future<Lk21PagedResult> _advancedSearch({
    required String query,
    required String sort,
    required int page,
    required int rows,
  }) async {
    final uri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': query,
      'fl[]': [
        'identifier',
        'title',
        'year',
        'description',
        'avg_rating',
        'downloads',
        'subject',
        'runtime',
      ],
      'sort[]': sort,
      'rows': rows.toString(),
      'page': page.toString(),
      'output': 'json',
    });

    final res = await StreamResilience.get(
      uri.toString(),
      headers: _headers,
      timeout: const Duration(seconds: 15),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Archive.org HTTP ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    final response = decoded is Map ? decoded['response'] : null;
    final docs = response is Map && response['docs'] is List
        ? response['docs'] as List
        : const [];
    final numFound = response is Map ? (response['numFound'] as int? ?? 0) : 0;

    final items = <Lk21Film>[];
    for (final raw in docs) {
      if (raw is! Map) continue;
      final id = (raw['identifier'] ?? '').toString().trim();
      final title = MetadataNormalizer.cleanTitle((raw['title'] ?? '').toString());
      if (id.isEmpty || title.isEmpty) continue;

      final subjects = _parseStringList(raw['subject']).take(4).toList();
      final year = lk21Int(raw['year']);
      final rating = lk21Double(raw['avg_rating']);
      final runtime = lk21OptString(raw['runtime']);

      items.add(Lk21Film(
        filmId: 'archive:$id',
        title: title,
        poster: '$baseUrl/services/img/${Uri.encodeComponent(id)}',
        quality: 'HD',
        rating: rating != null ? double.parse((rating * 2).toStringAsFixed(1)) : null,
        year: year,
        duration: runtime,
        genres: subjects,
        type: 'movie',
        source: sourceId,
      ));
    }

    final lastPage = numFound > 0 ? ((numFound - 1) ~/ rows) + 1 : page;
    return Lk21PagedResult(
      items: items,
      hasNextPage: page * rows < numFound,
      page: page,
      lastPage: lastPage,
    );
  }

  String _rawIdentifier(String filmId) =>
      filmId.startsWith('archive:') ? filmId.substring('archive:'.length) : filmId;

  Future<Lk21FilmDetail> getFilmDetail(String filmId) async {
    final id = _rawIdentifier(filmId);
    final metaUrl = '$baseUrl/metadata/${Uri.encodeComponent(id)}';
    final res = await StreamResilience.get(
      metaUrl,
      headers: _headers,
      timeout: const Duration(seconds: 15),
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('Archive.org metadata HTTP ${res.statusCode}');
    }

    final decoded = jsonDecode(res.body);
    final meta = decoded is Map && decoded['metadata'] is Map
        ? Map<String, dynamic>.from(decoded['metadata'] as Map)
        : <String, dynamic>{};
    final files = decoded is Map && decoded['files'] is List
        ? decoded['files'] as List
        : const [];

    final title = MetadataNormalizer.cleanTitle(
      (meta['title'] ?? id).toString(),
    );
    final rawDesc = meta['description'];
    final synopsis = rawDesc is List
        ? rawDesc.join('\n')
        : (rawDesc ?? '').toString().replaceAll(RegExp(r'<[^>]*>'), '').trim();
    final subjects = _parseStringList(meta['subject']);
    final year = lk21OptString(meta['year']);
    final director = lk21OptString(meta['director'] ?? meta['creator']);
    final runtime = lk21OptString(meta['runtime']);

    final mp4Files = _extractMp4Files(id, files);
    final servers = mp4Files
        .map((f) => Lk21Server(
              name: f.server,
              label: '${f.server} (${f.quality})',
              url: f.url,
            ))
        .toList(growable: false);

    final ep = EpisodeDetails(
      episodeLink: id,
      episodeNumber: 1,
      episodeTitle: title,
      sourceId: playerSourceId,
      animeId: 'archive:$id',
      episodeId: id,
      metadata: jsonEncode({
        'identifier': id,
        'streams': mp4Files.map((s) => s.toMap()).toList(growable: false),
      }),
    );

    return Lk21FilmDetail(
      filmId: 'archive:$id',
      title: title,
      poster: '$baseUrl/services/img/${Uri.encodeComponent(id)}',
      synopsis: synopsis,
      duration: runtime,
      quality: mp4Files.isNotEmpty ? mp4Files.first.quality : 'HD',
      year: year,
      director: director,
      genres: subjects
          .take(6)
          .map((s) => Lk21Genre(title: s, genreId: s.toLowerCase()))
          .toList(growable: false),
      episodeList: [ep],
      servers: servers,
      baseUrl: baseUrl,
    );
  }

  List<VideoStream> _extractMp4Files(String id, List<dynamic> files) {
    String? bestSubUrl;
    String? bestSubFmt;

    // Look for Indonesian subtitle first, then any SRT/VTT subtitle
    for (final raw in files) {
      if (raw is! Map) continue;
      final name = (raw['name'] ?? '').toString();
      final lower = name.toLowerCase();
      if (!lower.endsWith('.srt') && !lower.endsWith('.vtt')) continue;
      final url = '$baseUrl/download/${Uri.encodeComponent(id)}/${Uri.encodeComponent(name)}';
      final fmt = lower.endsWith('.vtt') ? 'vtt' : 'srt';
      if (MetadataNormalizer.isIndonesianSubtitle(name)) {
        bestSubUrl = url;
        bestSubFmt = fmt;
        break;
      }
      bestSubUrl ??= url;
      bestSubFmt ??= fmt;
    }

    final streams = <VideoStream>[];
    for (final raw in files) {
      if (raw is! Map) continue;
      final name = (raw['name'] ?? '').toString();
      if (!name.toLowerCase().endsWith('.mp4')) continue;
      final height = lk21Int(raw['height']);
      final quality = height != null && height > 0
          ? '${height}p'
          : (name.contains('512kb') ? '360p' : '480p');
      final url = '$baseUrl/download/${Uri.encodeComponent(id)}/${Uri.encodeComponent(name)}';
      streams.add(VideoStream(
        quality: quality,
        url: url,
        server: 'Archive.org MP4 ($quality)',
        backup: name.contains('512kb'),
        subtitle: bestSubUrl,
        subtitleFormat: bestSubFmt,
        sourceId: playerSourceId,
        animeId: 'archive:$id',
        episodeId: id,
        episodeNumber: 1,
      ));
    }

    return MetadataNormalizer.normalizeAndDeduplicateStreams(streams);
  }

  String streamMetadataFor(Lk21FilmDetail detail, {Lk21Server? only}) {
    final id = _rawIdentifier(detail.filmId);
    if (only != null) {
      return jsonEncode({
        'identifier': id,
        'streams': [
          VideoStream(
            quality: detail.quality ?? 'HD',
            url: only.url,
            server: only.name,
            backup: false,
            sourceId: playerSourceId,
            animeId: detail.filmId,
            episodeId: id,
            episodeNumber: 1,
          ).toMap(),
        ],
      });
    }
    return detail.episodeList.isNotEmpty
        ? (detail.episodeList.first.metadata ?? '')
        : '';
  }

  List<String> _parseStringList(dynamic raw) {
    if (raw is List) {
      return raw.map((e) => e.toString().trim()).where((s) => s.isNotEmpty).toList();
    }
    if (raw is String && raw.trim().isNotEmpty) {
      return raw
          .split(RegExp(r'[;,]'))
          .map((e) => e.trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return const [];
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final res = await searchFilms(query);
    return res.items
        .map((f) => <String, String?>{
              'name': f.title,
              'imageUrl': f.poster,
              'alias': f.filmId,
            })
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(
    String aliasId, {
    bool dub = false,
  }) async {
    final detail = await getFilmDetail(aliasId);
    return detail.episodeList.map((e) => e.toMap()).toList(growable: false);
  }

  @override
  Future<void> getStreams(
    String episodeId,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) async {
    try {
      if (metadata != null && metadata.trim().isNotEmpty) {
        try {
          final parsed = jsonDecode(metadata);
          if (parsed is Map && parsed['streams'] is List) {
            final streams = (parsed['streams'] as List)
                .whereType<Map>()
                .map((m) => VideoStream.fromMap(Map<String, dynamic>.from(m)))
                .toList();
            if (streams.isNotEmpty) {
              update(streams, true);
              return;
            }
          }
        } catch (_) {}
      }

      final id = _rawIdentifier(episodeId);
      final metaUrl = '$baseUrl/metadata/${Uri.encodeComponent(id)}';
      final res = await StreamResilience.get(
        metaUrl,
        headers: _headers,
        timeout: const Duration(seconds: 15),
      );
      if (res.statusCode >= 200 && res.statusCode < 300) {
        final decoded = jsonDecode(res.body);
        final files = decoded is Map && decoded['files'] is List
            ? decoded['files'] as List
            : const [];
        final streams = _extractMp4Files(id, files);
        if (streams.isNotEmpty) {
          update(streams, false);
        }
      }
    } catch (e) {
      Logs.app.log('<ARCHIVE-CINEMA> getStreams failed ($episodeId): $e');
    } finally {
      update(const [], true);
    }
  }

  @override
  Future<void> getDownloadSources(
    String episodeUrl,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) =>
      getStreams(episodeUrl, update, dub: dub, metadata: metadata);
}
