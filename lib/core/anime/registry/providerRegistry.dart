import 'dart:async';

import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/animeProvider.dart';
import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/core/anime/providers/sourceMatch.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/anime/registry/concurrencyLimiter.dart';
import 'package:kumaanime/core/anime/registry/metadataNormalizer.dart';
import 'package:kumaanime/core/anime/registry/providerHealthMonitor.dart';
import 'package:kumaanime/core/anime/registry/responseCache.dart';
import 'package:kumaanime/core/app/logging.dart';

enum ProviderKind { anime, movie, both }

enum ProviderLanguage { en, id, multi }

/// Metadata + factory handle for a registered anime/movie scraping provider.
class RegisteredProvider {
  final String id;
  final String name;
  final ProviderKind kind;
  final ProviderLanguage language;
  final int priority;
  final bool supportDownloads;
  final bool allowFallback;
  final List<String> mirrors;
  final AnimeProvider provider;
  final AnimeLangSource? langSource;

  const RegisteredProvider({
    required this.id,
    required this.name,
    required this.kind,
    required this.language,
    required this.provider,
    this.langSource,
    this.priority = 50,
    this.supportDownloads = true,
    this.allowFallback = true,
    this.mirrors = const [],
  });

  String get inbuiltIdentifier => '${id}_inbuilt';

  ProviderDetails toProviderDetails() => ProviderDetails(
        name: name,
        identifier: inbuiltIdentifier,
        version: '2.0.0',
        supportDownloads: supportDownloads,
      );
}

class AggregatedSearchHit {
  final String providerId;
  final String title;
  final String? imageUrl;
  final String alias;

  const AggregatedSearchHit({
    required this.providerId,
    required this.title,
    required this.alias,
    this.imageUrl,
  });

  Map<String, String?> toLegacyMap() => {
        'name': title,
        'imageUrl': imageUrl,
        'alias': alias,
        'providerId': providerId,
      };
}

class FallbackStreamResult {
  final String resolvedProviderId;
  final List<VideoStream> streams;
  final Map<String, Object> errors;

  const FallbackStreamResult({
    required this.resolvedProviderId,
    required this.streams,
    required this.errors,
  });

  bool get hasStreams => streams.isNotEmpty;
}

/// Modular provider registry managing anime & movie scrapers with:
/// - dynamic registration
/// - bounded concurrency parallel fetching
/// - TTL + LRU response caching with in-flight deduplication
/// - retry + exponential backoff
/// - health monitoring + circuit breaking
/// - automatic cross-provider fallback and server switching
class ProviderRegistry {
  ProviderRegistry._();

  static final ProviderRegistry instance = ProviderRegistry._();

  final Map<String, RegisteredProvider> _providers =
      <String, RegisteredProvider>{};
  final ConcurrencyLimiter _limiter = ConcurrencyLimiter(maxConcurrent: 4);
  final ResponseCache _cache = ResponseCache(maxEntries: 256);
  final ProviderHealthMonitor _health = ProviderHealthMonitor.instance;

  ConcurrencyLimiter get limiter => _limiter;
  ResponseCache get cache => _cache;
  ProviderHealthMonitor get health => _health;

  static String normalizeId(String id) =>
      id.trim().toLowerCase().replaceAll('_inbuilt', '');

  void register(RegisteredProvider entry) {
    _providers[normalizeId(entry.id)] = entry;
  }

  void unregister(String id) {
    _providers.remove(normalizeId(id));
  }

  bool contains(String id) => _providers.containsKey(normalizeId(id));

  RegisteredProvider? getEntry(String id) => _providers[normalizeId(id)];

  AnimeProvider? getProvider(String id) => _providers[normalizeId(id)]?.provider;

  List<RegisteredProvider> get all => _providers.values.toList(growable: false);

  (String, RegisteredProvider) _requireProvider(String providerId) {
    final id = normalizeId(providerId);
    final entry = _providers[id];
    if (entry == null) {
      throw StateError('Provider $providerId is not registered.');
    }
    return (id, entry);
  }

  Future<List<T>> _loadList<T>(
    String providerId,
    String cacheKey,
    Future<List<T>> Function() load, {
    required Duration ttl,
    required bool forceRefresh,
    int maxRetries = 1,
  }) {
    return _cache.getOrLoad<List<T>>(
      cacheKey,
      () => _runWithRetry(providerId, load, maxRetries: maxRetries),
      ttl: ttl,
      forceRefresh: forceRefresh,
      shouldCache: (items) => items.isNotEmpty,
    );
  }

  List<RegisteredProvider> query({
    ProviderKind? kind,
    ProviderLanguage? language,
    bool fallbackOnly = false,
    bool healthyOnly = false,
  }) {
    final matching = _providers.values.where((entry) {
      if (kind != null &&
          entry.kind != kind &&
          entry.kind != ProviderKind.both) {
        return false;
      }
      if (language != null &&
          entry.language != language &&
          entry.language != ProviderLanguage.multi) {
        return false;
      }
      return !fallbackOnly || entry.allowFallback;
    });

    final rankedIds = _health.rank(
      matching.map((e) => e.id),
      basePriority: (id) => _providers[id]?.priority ?? 0,
      excludeCircuitOpen: healthyOnly,
    );

    return rankedIds
        .map((id) => _providers[id])
        .whereType<RegisteredProvider>()
        .toList(growable: false);
  }

  /// Cached, health-tracked search on a single provider with retry.
  Future<List<Map<String, String?>>> searchProvider(
    String providerId,
    String queryText, {
    Duration timeout = const Duration(seconds: 14),
    int maxRetries = 1,
    bool forceRefresh = false,
  }) async {
    final (normId, entry) = _requireProvider(providerId);
    final q = queryText.trim();
    if (q.isEmpty) return const [];

    return _loadList(
      normId,
      'search::$normId::${q.toLowerCase()}',
      () => entry.provider.search(q).timeout(timeout),
      maxRetries: maxRetries,
      ttl: const Duration(minutes: 6),
      forceRefresh: forceRefresh,
    );
  }

  /// Parallel multi-provider search with bounded concurrency, health ranking,
  /// and deduplication by provider and alias.
  Future<List<AggregatedSearchHit>> searchAcrossProviders(
    String queryText, {
    ProviderKind kind = ProviderKind.anime,
    ProviderLanguage? language,
    int maxProviders = 5,
    Duration perProviderTimeout = const Duration(seconds: 12),
  }) async {
    final q = queryText.trim();
    if (q.isEmpty) return const [];

    final candidates = query(
      kind: kind,
      language: language,
      fallbackOnly: true,
      healthyOnly: true,
    ).take(maxProviders);

    if (candidates.isEmpty) return const [];

    final batches = await _limiter.mapBounded(candidates, (entry) async {
      try {
        final raw = await searchProvider(
          entry.id,
          q,
          timeout: perProviderTimeout,
        );
        return raw
            .where((m) => (m['alias'] ?? '').trim().isNotEmpty)
            .map((m) => AggregatedSearchHit(
                  providerId: entry.id,
                  title: MetadataNormalizer.cleanTitle(m['name'] ?? ''),
                  imageUrl: m['imageUrl'] ?? m['image'],
                  alias: m['alias']!.trim(),
                ))
            .where((hit) => hit.title.isNotEmpty)
            .toList(growable: false);
      } catch (e) {
        Logs.app.log('<REGISTRY> search ${entry.id} failed: $e');
        return const <AggregatedSearchHit>[];
      }
    });

    final seenKeys = <String>{};
    final merged = <AggregatedSearchHit>[];
    for (final batch in batches) {
      for (final hit in batch) {
        final key = '${hit.providerId}::${hit.alias}';
        if (seenKeys.add(key)) {
          merged.add(hit);
        }
      }
    }
    return merged;
  }

  /// Cached, health-tracked episode listing for a single provider.
  Future<List<EpisodeDetails>> getEpisodes(
    String providerId,
    String animeAlias, {
    bool dub = false,
    Duration timeout = const Duration(seconds: 16),
    bool forceRefresh = false,
  }) async {
    final (normId, entry) = _requireProvider(providerId);
    return _loadList(
      normId,
      'episodes::$normId::$animeAlias::dub=$dub',
      () async {
        final raw = await entry.provider
            .getAnimeEpisodeLink(animeAlias, dub: dub)
            .timeout(timeout);
        final sourceId = entry.inbuiltIdentifier;
        return raw
            .map((e) => EpisodeDetails.fromMap(e).withProvenance(
                  sourceId: sourceId,
                  animeId: animeAlias,
                ))
            .toList(growable: false);
      },
      ttl: const Duration(minutes: 10),
      forceRefresh: forceRefresh,
    );
  }

  /// Collects streams for an episode from a single provider with caching & health tracking.
  Future<List<VideoStream>> collectStreams(
    String providerId,
    String episodeId, {
    bool dub = false,
    String? metadata,
    Duration timeout = const Duration(seconds: 25),
    bool forceRefresh = false,
  }) async {
    final (normId, entry) = _requireProvider(providerId);

    return _loadList(
      normId,
      'streams::$normId::$episodeId::dub=$dub::${metadata ?? ''}',
      () async {
        final collected = <VideoStream>[];
        final sourceId = entry.inbuiltIdentifier;
        await entry.provider
            .getStreams(
              episodeId,
              (list, _) {
                collected.addAll(list.map((s) => VideoStream(
                      quality: s.quality,
                      url: s.url,
                      server: s.server,
                      backup: s.backup,
                      subtitle: s.subtitle,
                      subtitleFormat: s.subtitleFormat,
                      customHeaders: s.customHeaders,
                      sourceId: s.sourceId ?? sourceId,
                      animeId: s.animeId,
                      episodeId: s.episodeId ?? episodeId,
                      episodeNumber: s.episodeNumber,
                      serverId: s.serverId,
                    )));
              },
              dub: dub,
              metadata: metadata,
            )
            .timeout(timeout);
        final normalized = MetadataNormalizer.normalizeAndDeduplicateStreams(collected);
        if (normalized.isEmpty) {
          throw StateError('No playable streams from $normId');
        }
        return normalized;
      },
      ttl: const Duration(minutes: 4),
      forceRefresh: forceRefresh,
    );
  }

  /// Automatic cross-provider fallback for resolving playable streams by title
  /// & episode number across ranked healthy providers (bounded concurrency).
  Future<FallbackStreamResult> resolveStreamsWithFallback({
    required String title,
    required int episodeNumber,
    ProviderKind kind = ProviderKind.anime,
    ProviderLanguage? language,
    String? preferredProviderId,
    bool dub = false,
    int maxProviders = 4,
    void Function(List<VideoStream> batch, String providerId)? onBatch,
  }) async {
    final candidates = query(
      kind: kind,
      language: language,
      fallbackOnly: true,
      healthyOnly: true,
    ).toList();

    if (preferredProviderId != null) {
      final normPref = normalizeId(preferredProviderId);
      final idx = candidates.indexWhere((e) => e.id == normPref);
      if (idx > 0) {
        final pref = candidates.removeAt(idx);
        candidates.insert(0, pref);
      }
    }

    final limited = candidates.take(maxProviders);
    final errors = <String, Object>{};
    final collected = <VideoStream>[];
    String resolvedId = '';

    await _limiter.mapBounded(limited, (entry) async {
      try {
        final searchResults = await searchProvider(
          entry.id,
          title,
          timeout: const Duration(seconds: 12),
        );
        if (searchResults.isEmpty) return;
        final match = SourceSearchMatcher.confidentMatch(searchResults, [title]);
        final alias = match?.result['alias']?.trim();
        if (alias == null || alias.isEmpty) return;

        final episodes = await getEpisodes(entry.id, alias, dub: dub);
        final target = episodes.where((e) => e.episodeNumber == episodeNumber).firstOrNull;
        if (target == null) return;

        final streams = await collectStreams(
          entry.id,
          target.episodeLink,
          dub: dub,
          metadata: target.metadata,
        );
        if (streams.isNotEmpty) {
          if (resolvedId.isEmpty) resolvedId = entry.id;
          collected.addAll(streams);
          onBatch?.call(streams, entry.id);
        }
      } catch (e) {
        errors[entry.id] = e;
      }
    });

    return FallbackStreamResult(
      resolvedProviderId: resolvedId,
      streams: MetadataNormalizer.normalizeAndDeduplicateStreams(collected),
      errors: errors,
    );
  }

  /// Selects the next best server stream excluding [failedUrls], supporting
  /// seamless server switching when playback fails mid-stream.
  VideoStream? nextBestServer(
    List<VideoStream> available, {
    Set<String> failedUrls = const {},
    String? currentUrl,
  }) {
    final ranked = MetadataNormalizer.normalizeAndDeduplicateStreams(available);
    for (final stream in ranked) {
      if (stream.url == currentUrl) continue;
      if (failedUrls.contains(stream.url)) continue;
      return stream;
    }
    return null;
  }

  /// Actively probes registered providers using a lightweight search query and
  /// returns live health snapshots.
  Future<Map<String, ProviderHealthSnapshot>> probeHealth({
    ProviderKind? kind,
    String probeQuery = 'naruto',
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final targets = query(kind: kind);
    await _limiter.mapBounded(targets, (entry) async {
      try {
        final res = await searchProvider(
          entry.id,
          probeQuery,
          timeout: timeout,
          maxRetries: 0,
          forceRefresh: true,
        );
        if (res.isEmpty) {
          _health.recordFailure(entry.id, StateError('Empty search probe'));
        }
      } catch (_) {
        // Already recorded inside searchProvider -> _runWithRetry.
      }
    });
    return {
      for (final entry in targets) entry.id: _health.snapshot(entry.id),
    };
  }

  Future<T> _runWithRetry<T>(
    String providerId,
    Future<T> Function() action, {
    required int maxRetries,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= maxRetries; attempt++) {
      try {
        return await _health.track(providerId, action);
      } catch (e) {
        lastError = e;
        if (attempt < maxRetries) {
          await Future<void>.delayed(Duration(milliseconds: 350 * (attempt + 1)));
        }
      }
    }
    throw lastError!;
  }
}
