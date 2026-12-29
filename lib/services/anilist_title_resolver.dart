import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/titleNormalizer.dart';
import 'package:kumaanime/core/database/anilist/anilist.dart';

class ResolvedTitles {
  final int? anilistId;
  final List<String> candidates;
  final bool isAnime;

  const ResolvedTitles({
    this.anilistId,
    required this.candidates,
    this.isAnime = false,
  });
}

class AnilistTitleResolver {
  AnilistTitleResolver._();

  static final instance = AnilistTitleResolver._();

  final Anilist _anilist = Anilist();
  final Map<int, ResolvedTitles> _idCache = {};
  final Map<String, ResolvedTitles> _titleCache = {};

  Future<ResolvedTitles> resolveById(int anilistId,
      {String? fallbackTitle}) async {
    final cached = _idCache[anilistId];
    if (cached != null) return cached;

    try {
      final info = await _anilist.getAnimeInfo(anilistId);
      final candidates = TitleNormalizer.candidateTitles(
        title: info.title,
        synonyms: info.synonyms.map((e) => e?.toString()).toList(),
        fallback: fallbackTitle,
      );
      final resolved = ResolvedTitles(
        anilistId: anilistId,
        candidates: candidates,
        isAnime: true,
      );
      Logs.subtitle.log(
          "[RESOLVER] id=$anilistId candidates=${candidates.join(' | ')}");
      _idCache[anilistId] = resolved;
      return resolved;
    } catch (err) {
      Logs.subtitle.log("[RESOLVER] resolveById($anilistId) failed: $err");
      final candidates =
          TitleNormalizer.candidateTitles(fallback: fallbackTitle);
      return ResolvedTitles(anilistId: anilistId, candidates: candidates);
    }
  }

  Future<ResolvedTitles> resolveByTitle(String rawTitle) async {
    final normalized = TitleNormalizer.normalize(rawTitle);
    Logs.subtitle
        .log("[RESOLVER] original='$rawTitle' normalized='$normalized'");
    if (normalized.isEmpty) {
      return const ResolvedTitles(candidates: []);
    }

    final cached = _titleCache[normalized.toLowerCase()];
    if (cached != null) return cached;

    try {
      final results = await _anilist.search(normalized);
      if (results.isNotEmpty) {
        int? bestId;
        double bestScore = 0;
        for (final r in results) {
          for (final t in r.title.values) {
            if (t == null) continue;
            final score = TitleNormalizer.similarity(normalized, t);
            if (score > bestScore) {
              bestScore = score;
              bestId = r.id;
            }
          }
        }
        Logs.subtitle
            .log("[RESOLVER] best match id=$bestId score=$bestScore");
        if (bestId != null && bestScore >= 0.5) {
          final resolved =
              await resolveById(bestId, fallbackTitle: normalized);
          _titleCache[normalized.toLowerCase()] = resolved;
          return resolved;
        }
      }
    } catch (err) {
      Logs.subtitle.log("[RESOLVER] resolveByTitle failed: $err");
    }

    final fallback = ResolvedTitles(candidates: [normalized]);
    _titleCache[normalized.toLowerCase()] = fallback;
    return fallback;
  }
}
