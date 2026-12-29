import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/sourceMatch.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/registry.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/ui/models/sources.dart';

/// English anime source backed by AniList for browsing and the inbuilt
/// SourceManager providers for stream resolution.
class EnglishSource implements AnimeLangSource, AnimeProvider {
  final Anilist _anilist = Anilist();

  EnglishSource() {
    SourceManager.instance.registerRuntimeProvider(playerSourceId, this);
  }

  static const List<String> _genres = [
    'Action',
    'Adventure',
    'Comedy',
    'Drama',
    'Ecchi',
    'Fantasy',
    'Horror',
    'Mahou Shoujo',
    'Mecha',
    'Music',
    'Mystery',
    'Psychological',
    'Romance',
    'Sci-Fi',
    'Slice of Life',
    'Sports',
    'Supernatural',
    'Thriller',
  ];

  String _stripHtml(String? input) {
    if (input == null) return '';
    return input
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&mldr;', '...')
        .replaceAll('&amp;', '&')
        .trim();
  }

  String _pickTitle(Map<String, dynamic> title) {
    return (title['english'] ?? title['romaji'] ?? title['native'] ?? '')
        .toString();
  }

  SubIndoAnime _mapMedia(Map<String, dynamic> media) {
    final title = Map<String, dynamic>.from(media['title'] ?? {});
    final score = media['averageScore'];
    final episodes = media['episodes'];
    return SubIndoAnime(
      animeId: media['id'].toString(),
      title: _pickTitle(title),
      poster: (media['coverImage']?['large'] ?? '').toString(),
      score: score is int ? (score / 10).toString() : null,
      status: media['status']?.toString(),
      episodes: episodes != null ? episodes.toString() : null,
    );
  }

  Future<SubIndoPagedResult> _browse(String filters, int page) async {
    final query = '''
      {
        Page(page: $page, perPage: 24) {
          pageInfo { hasNextPage }
          media(type: ANIME, $filters, isAdult: false) {
            id
            title { english romaji native }
            coverImage { large }
            averageScore
            episodes
            status
            genres
          }
        }
      }
    ''';

    final data = await _anilist.fetchQuery(query, null);
    final page0 = data?['Page'];
    if (page0 == null) return SubIndoPagedResult(items: [], hasNextPage: false);

    final List<dynamic> media = page0['media'] ?? [];
    final bool hasNextPage = page0['pageInfo']?['hasNextPage'] == true;

    final items =
        media.map((e) => _mapMedia(Map<String, dynamic>.from(e))).toList();
    return SubIndoPagedResult(items: items, hasNextPage: hasNextPage);
  }

  @override
  Future<SubIndoPagedResult> getOngoing({int page = 1}) {
    return _browse('status: RELEASING, sort: POPULARITY_DESC', page);
  }

  @override
  Future<SubIndoPagedResult> getCompleted({int page = 1}) {
    return _browse('status: FINISHED, sort: POPULARITY_DESC', page);
  }

  @override
  Future<SubIndoPagedResult> getByGenre(String genreId, {int page = 1}) {
    return _browse('genre: "$genreId", sort: POPULARITY_DESC', page);
  }

  @override
  Future<List<SubIndoAnime>> searchAnime(String query) async {
    final gquery = '''
      {
        Page(page: 1, perPage: 24) {
          media(type: ANIME, search: "$query", isAdult: false, sort: SEARCH_MATCH) {
            id
            title { english romaji native }
            coverImage { large }
            averageScore
            episodes
            status
            genres
          }
        }
      }
    ''';

    final data = await _anilist.fetchQuery(gquery, RequestType.media);
    if (data == null) return [];
    final List<dynamic> media = data;
    return media.map((e) => _mapMedia(Map<String, dynamic>.from(e))).toList();
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final results = await searchAnime(query);
    return results
        .map((item) => <String, String?>{
              'name': item.title,
              'imageUrl': item.poster,
              'alias': item.animeId,
            })
        .toList(growable: false);
  }

  @override
  Future<List<SubIndoGenre>> getGenres() async {
    return _genres.map((e) => SubIndoGenre(title: e, genreId: e)).toList();
  }

  @override
  Future<SubIndoAnimeDetail> getDetail(String animeId) async {
    final id = int.parse(animeId);
    final AnilistInfo info = await _anilist.getAnimeInfo(id);

    final primaryTitle = _pickTitle(info.title);

    final episodeList = _episodeLinks(animeId, primaryTitle, info.episodes ?? 12);

    final genres = info.genres
        .map((e) => e.toString())
        .map((e) => SubIndoGenre(title: e, genreId: e))
        .toList();

    return SubIndoAnimeDetail(
      title: primaryTitle,
      japanese: info.title['native'],
      score: info.rating?.toString(),
      type: info.type,
      status: info.status,
      episodes: info.episodes?.toString(),
      duration: info.duration,
      aired: info.aired['start'],
      studios: info.studios.whereType<String>().join(', '),
      poster: info.cover,
      synopsis: _stripHtml(info.synopsis),
      genres: genres,
      episodeList: episodeList,
    );
  }

  List<EpisodeDetails> _episodeLinks(String animeId, String title, int count) =>
      List.generate(count, (index) {
        final number = index + 1;
        return EpisodeDetails(
          episodeLink: '$animeId::$number::$title',
          episodeNumber: number,
          episodeTitle: 'Episode $number',
          sourceId: playerSourceId,
          animeId: animeId,
          episodeId: '$animeId::$number',
        );
      });

  SubIndoAnimeDetail savedDetail(String animeId, WatchHistoryEntry entry) =>
      SubIndoAnimeDetail(
        title: entry.title,
        poster: entry.coverImage,
        score: entry.rating?.toString(),
        episodes: entry.totalEpisodes?.toString(),
        synopsis: '',
        episodeList: _episodeLinks(animeId, entry.title, entry.totalEpisodes ?? entry.episode!),
      );

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(
    String aliasId, {
    bool dub = false,
  }) async {
    final detail = await getDetail(aliasId);
    return detail.episodeList
        .map((episode) => episode.toMap())
        .toList(growable: false);
  }

  @override
  Future<void> getStreams(
      String episodeId, Function(List<VideoStream>, bool) update,
      {bool dub = false, String? metadata}) async {
    final parts = episodeId.split('::');
    final String animeId = parts.isNotEmpty ? parts.first : '';
    final int epNum = parts.length > 1 ? (int.tryParse(parts[1]) ?? 1) : 1;
    final String title = parts.length > 2 ? parts[2] : '';

    final registry = SourceManager.instance.registry;
    final Set<String> seenStreams = {};
    final List<VideoStream> aggregated = [];

    final candidates = registry.query(
      kind: ProviderKind.anime,
      language: ProviderLanguage.en,
      fallbackOnly: true,
      healthyOnly: true,
    );

    await registry.limiter.mapBounded(candidates, (source) async {
      try {
        final streams = await _resolveProviderStreams(
          source.inbuiltIdentifier,
          title,
          epNum,
          dub,
        ).timeout(const Duration(seconds: 15));
        if (streams.isEmpty) return;

        final previousCount = aggregated.length;
        for (final stream in streams) {
          final canonical = VideoStream(
            quality: stream.quality,
            url: stream.url,
            server: stream.server,
            backup: stream.backup,
            subtitle: stream.subtitle,
            subtitleFormat: stream.subtitleFormat,
            customHeaders: stream.customHeaders,
            sourceId: playerSourceId,
            animeId: animeId,
            episodeId: '$animeId::$epNum',
            episodeNumber: epNum,
            serverId: AnimeStreamContext.composeKey([
              stream.sourceId,
              stream.resolvedServerId,
            ]),
          );
          if (seenStreams.add(canonical.dedupKey)) {
            aggregated.add(canonical);
          }
        }
        if (aggregated.length != previousCount) {
          update(
            MetadataNormalizer.normalizeAndDeduplicateStreams(aggregated),
            false,
          );
        }
      } catch (_) {}
    });

    update([], true);
  }

  Future<List<VideoStream>> _resolveProviderStreams(
      String sourceId, String title, int epNum, bool dub) async {
    final manager = SourceManager.instance;
    manager.useInbuiltProviders = true;

    if (title.trim().isEmpty) return [];

    final results = await manager.searchInSource(sourceId, title);
    if (results.isEmpty) return [];

    final match = SourceSearchMatcher.confidentMatch(results, [title]);
    final alias = match?.result['alias']?.trim();
    if (alias == null || alias.isEmpty) return [];

    final episodes = await manager.getAnimeEpisodes(sourceId, alias, dub: dub);
    final ep = episodes.where((episode) => episode.episodeNumber == epNum).singleOrNull;
    if (ep == null) return [];
    final context = ep.streamContext;
    if (context == null) return [];

    final collected = <VideoStream>[];
    final seen = <String>{};
    await manager.getStreams(
      sourceId,
      ep.episodeLink,
      (list, finished) {
        collected.addAll(list.where((stream) => seen.add(stream.dedupKey)));
      },
      dub: dub,
      metadata: ep.metadata,
      context: context,
    );
    return collected;
  }

  @override
  String get playerSourceId => sourceId;
  static const sourceId = 'gojo_inbuilt';

  @override
  String get providerName => 'English Aggregator';

  @override
  Future<void> getDownloadSources(
    String episodeUrl,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) {
    throw UnimplementedError();
  }

  @override
  String get watchedNamespace => 'en';
}
