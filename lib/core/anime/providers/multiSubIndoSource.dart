import 'package:kumaanime/core/anime/providers/animeIndo.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/samehadaku.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/registry.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/ui/models/sources.dart';

/// Multi-source Sub-Indo anime aggregator combining OtakuDesu, Samehadaku,
/// and AnimeIndo with health-aware routing, automatic fallback, and title
/// deduplication.
class MultiSubIndoSource implements AnimeLangSource, AnimeProvider {
  MultiSubIndoSource() {
    SourceManager.instance.registerRuntimeProvider(playerSourceId, this);
  }

  static const String _sep = '::';
  static const String _defaultSource = 'otakudesu';

  late final _sources = <String, ({AnimeLangSource source, int priority})>{
    _defaultSource: (source: OtakuDesu(), priority: 95),
    'samehadaku': (source: SamehadakuProvider(), priority: 92),
    'animeindo': (source: AnimeIndoProvider(), priority: 90),
  };

  Iterable<(String id, AnimeLangSource source)> _orderedSources() {
    final ranked = ProviderHealthMonitor.instance.rank(
      _sources.keys,
      basePriority: (id) => _sources[id]!.priority,
    );
    return ranked.map((id) => (id, _sources[id]!.source));
  }

  String _tagId(String sourceId, String rawId) =>
      rawId.contains(_sep) ? rawId : '$sourceId$_sep$rawId';

  (String sourceId, String rawId) _splitId(String tagged) {
    final idx = tagged.indexOf(_sep);
    if (idx <= 0) return (_defaultSource, tagged);
    return (tagged.substring(0, idx), tagged.substring(idx + _sep.length));
  }

  AnimeLangSource _sourceFor(String sourceId) =>
      (_sources[sourceId] ?? _sources[_defaultSource]!).source;

  List<SubIndoAnime> _tagList(String sourceId, List<SubIndoAnime> list) => list
      .map((a) => SubIndoAnime(
            animeId: _tagId(sourceId, a.animeId),
            title: MetadataNormalizer.cleanTitle(a.title),
            poster: a.poster,
            episodes: a.episodes,
            score: a.score,
            status: a.status,
            releaseDay: a.releaseDay,
            genres: a.genres,
          ))
      .toList(growable: false);

  @override
  Future<SubIndoPagedResult> getOngoing({int page = 1}) =>
      _browse('ongoing', (source) => source.getOngoing(page: page));

  @override
  Future<SubIndoPagedResult> getCompleted({int page = 1}) =>
      _browse('completed', (source) => source.getCompleted(page: page));

  Future<SubIndoPagedResult> _browse(
    String operation,
    Future<SubIndoPagedResult> Function(AnimeLangSource) load,
  ) async {
    final registry = ProviderRegistry.instance;
    final results = await registry.limiter.mapBounded(_orderedSources(), (entry) async {
      final (id, source) = entry;
      if (registry.health.isCircuitOpen(id)) return null;
      try {
        final page = await registry.health.track(
          id,
          () => load(source).timeout(const Duration(seconds: 14)),
        );
        return (id, page);
      } catch (e) {
        Logs.app.log('<MULTI-SUBINDO> $operation $id failed: $e');
        return null;
      }
    });

    final pages = results.nonNulls;
    return SubIndoPagedResult(
      items: MetadataNormalizer.deduplicateAnime(
        pages.expand((entry) => _tagList(entry.$1, entry.$2.items)),
      ),
      hasNextPage: pages.any((entry) => entry.$2.hasNextPage),
    );
  }

  @override
  Future<List<SubIndoGenre>> getGenres() async {
    for (final (id, src) in _orderedSources()) {
      try {
        final genres = await ProviderHealthMonitor.instance.track(
          id,
          () => src.getGenres().timeout(const Duration(seconds: 12)),
        );
        if (genres.isNotEmpty) return genres;
      } catch (_) {}
    }
    return const [];
  }

  @override
  Future<SubIndoPagedResult> getByGenre(String genreId, {int page = 1}) async {
    final merged = <SubIndoAnime>[];
    var hasNext = false;
    for (final (id, src) in _orderedSources()) {
      if (ProviderHealthMonitor.instance.isCircuitOpen(id)) continue;
      try {
        final res = await ProviderHealthMonitor.instance.track(
          id,
          () => src
              .getByGenre(genreId, page: page)
              .timeout(const Duration(seconds: 14)),
        );
        merged.addAll(_tagList(id, res.items));
        if (res.hasNextPage) hasNext = true;
        if (merged.length >= 24) break;
      } catch (_) {}
    }
    return SubIndoPagedResult(
      items: MetadataNormalizer.deduplicateAnime(merged),
      hasNextPage: hasNext,
    );
  }

  @override
  Future<List<SubIndoAnime>> searchAnime(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final limiter = ProviderRegistry.instance.limiter;
    final batches = await limiter.mapBounded(_orderedSources(), (entry) async {
      final (id, src) = entry;
      if (ProviderHealthMonitor.instance.isCircuitOpen(id)) {
        return const <SubIndoAnime>[];
      }
      try {
        final list = await ProviderHealthMonitor.instance.track(
          id,
          () => src.searchAnime(q).timeout(const Duration(seconds: 14)),
        );
        return _tagList(id, list);
      } catch (e) {
        Logs.app.log('<MULTI-SUBINDO> search $id failed: $e');
        return const <SubIndoAnime>[];
      }
    });

    return MetadataNormalizer.deduplicateAnime(batches.expand((e) => e));
  }

  @override
  Future<SubIndoAnimeDetail> getDetail(String animeId) async {
    final (sourceId, rawId) = _splitId(animeId);
    final detail = await ProviderHealthMonitor.instance.track(
      sourceId,
      () => _sourceFor(sourceId).getDetail(rawId),
    );
    final taggedEpisodes = detail.episodeList
        .map((ep) => EpisodeDetails(
              episodeLink: '$sourceId$_sep${ep.episodeLink}$_sep${detail.title}$_sep${ep.episodeNumber}',
              episodeNumber: ep.episodeNumber,
              episodeTitle: ep.episodeTitle,
              metadata: ep.metadata,
              sourceId: playerSourceId,
              animeId: animeId,
              episodeId: ep.episodeId,
            ))
        .toList(growable: false);

    return SubIndoAnimeDetail(
      title: detail.title,
      japanese: detail.japanese,
      score: detail.score,
      type: detail.type,
      status: detail.status,
      episodes: detail.episodes,
      duration: detail.duration,
      aired: detail.aired,
      studios: detail.studios,
      poster: detail.poster,
      synopsis: detail.synopsis,
      genres: detail.genres,
      episodeList: taggedEpisodes,
    );
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final list = await searchAnime(query);
    return list
        .map((a) => <String, String?>{
              'name': a.title,
              'imageUrl': a.poster,
              'alias': a.animeId,
            })
        .toList(growable: false);
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(
    String aliasId, {
    bool dub = false,
  }) async {
    final detail = await getDetail(aliasId);
    return detail.episodeList.map((e) => e.toMap()).toList(growable: false);
  }

  @override
  Future<void> getStreams(
    String episodeId,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) async {
    final parts = episodeId.split(_sep);
    final sourceId = parts.isNotEmpty ? parts[0] : _defaultSource;
    final rawEpId = parts.length > 1 ? parts[1] : episodeId;
    final title = parts.length > 2 ? parts[2] : '';
    final epNum = parts.length > 3 ? (int.tryParse(parts[3]) ?? 1) : 1;

    final collected = <VideoStream>[];
    try {
      await _sourceFor(sourceId).getStreams(
        rawEpId,
        (list, _) {
          if (list.isEmpty) return;
          collected.addAll(list);
          update(
            MetadataNormalizer.normalizeAndDeduplicateStreams(collected),
            false,
          );
        },
        dub: dub,
        metadata: metadata,
      );
    } catch (e) {
      Logs.app.log('<MULTI-SUBINDO> primary $sourceId streams failed: $e');
    }

    // Automatic fallback across other healthy Indonesian anime sources!
    if (collected.isEmpty && title.trim().isNotEmpty) {
      final fb = await ProviderRegistry.instance.resolveStreamsWithFallback(
        title: title,
        episodeNumber: epNum,
        kind: ProviderKind.anime,
        language: ProviderLanguage.id,
        preferredProviderId: sourceId,
        dub: dub,
        onBatch: (batch, _) {
          collected.addAll(batch);
          update(
            MetadataNormalizer.normalizeAndDeduplicateStreams(collected),
            false,
          );
        },
      );
      if (fb.streams.isNotEmpty) {
        update(fb.streams, false);
      }
    }

    update(const [], true);
  }

  @override
  Future<void> getDownloadSources(
    String episodeUrl,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) =>
      getStreams(episodeUrl, update, dub: dub, metadata: metadata);

  @override
  String get playerSourceId => sourceId;
  static const sourceId = 'subindo_multi_inbuilt';

  @override
  String get providerName => 'Sub Indo Multi-Source';

  @override
  String get watchedNamespace => 'id';
}
