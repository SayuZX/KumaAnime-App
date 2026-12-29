import 'package:kumaanime/core/commons/titleNormalizer.dart';

class SourceSearchMatch {
  final Map<String, String?> result;
  final double score;
  final bool exact;

  const SourceSearchMatch({
    required this.result,
    required this.score,
    required this.exact,
  });
}

class SourceSearchMatcher {
  SourceSearchMatcher._();

  static const double minimumScore = 0.86;
  static const double minimumLead = 0.08;

  static SourceSearchMatch? confidentMatch(
    Iterable<Map<String, String?>> results,
    Iterable<String> candidateTitles, {
    double minScore = minimumScore,
    double minLead = minimumLead,
  }) {
    final candidates = candidateTitles
        .map((title) => TitleNormalizer.normalize(title))
        .where((title) => title.isNotEmpty)
        .toSet()
        .toList(growable: false);
    if (candidates.isEmpty) return null;

    final unique = <String, Map<String, String?>>{};
    for (final result in results) {
      final alias = result['alias']?.trim() ?? '';
      final name = result['name']?.trim() ?? '';
      if (alias.isEmpty || name.isEmpty) continue;
      unique.putIfAbsent(alias, () => result);
    }
    if (unique.isEmpty) return null;

    final normalizedCandidates =
        candidates.map((value) => value.toLowerCase()).toSet();
    final exact = unique.values.where((result) {
      final normalized =
          TitleNormalizer.normalize(result['name'] ?? '').toLowerCase();
      return normalized.isNotEmpty && normalizedCandidates.contains(normalized);
    }).toList(growable: false);
    if (exact.length == 1) {
      return SourceSearchMatch(result: exact.single, score: 1, exact: true);
    }
    if (exact.length > 1) return null;

    final scored = <SourceSearchMatch>[];
    for (final result in unique.values) {
      final name = result['name'] ?? '';
      var best = 0.0;
      for (final candidate in candidates) {
        final score = TitleNormalizer.similarity(candidate, name);
        if (score > best) best = score;
      }
      scored.add(SourceSearchMatch(result: result, score: best, exact: false));
    }
    scored.sort((a, b) => b.score.compareTo(a.score));
    final best = scored.first;
    if (best.score < minScore) return null;
    if (scored.length > 1 && best.score - scored[1].score < minLead) {
      return null;
    }
    return best;
  }

  static List<Map<String, String?>> mergeResults(
    Iterable<List<Map<String, String?>>> batches,
  ) {
    final merged = <String, Map<String, String?>>{};
    for (final batch in batches) {
      for (final result in batch) {
        final alias = result['alias']?.trim() ?? '';
        if (alias.isEmpty) continue;
        merged.putIfAbsent(alias, () => result);
      }
    }
    return merged.values.toList(growable: false);
  }
}
