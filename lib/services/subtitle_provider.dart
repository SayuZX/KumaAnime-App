import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/titleNormalizer.dart';
import 'package:kumaanime/core/commons/enums/contentKind.dart';
import 'package:kumaanime/core/database/subsource/subsource.dart';
import 'package:kumaanime/core/database/subsource/subsourceTypes.dart';
import 'package:kumaanime/models/subtitle.dart';
import 'package:kumaanime/services/anilist_title_resolver.dart';
import 'package:kumaanime/services/subtitleLabels.dart';
import 'package:kumaanime/services/subtitle_repository.dart';

class ApiSubtitleRepositoryImpl implements SubtitleRepository {
  final SubSourceApi _api = SubSourceApi();

  @override
  Future<List<SubtitleTrack>> fetchSubtitleTracks(
    int animeId,
    int episodeNumber, {
    String? title,
    List<String> altTitles = const [],
    ContentKind contentKind = ContentKind.anime,
  }) async {
    final resolved = contentKind == ContentKind.movie
        ? ResolvedTitles(
            candidates: TitleNormalizer.candidateTitles(
              synonyms: altTitles,
              fallback: title,
            ),
          )
        : await _resolveCandidates(animeId, title, altTitles);
    if (resolved.candidates.isEmpty) {
      Logs.subtitle.log("[SUBS] no title candidates, skipping search");
      return [];
    }

    for (final candidate in resolved.candidates) {
      final tracks = await _searchCandidate(candidate, episodeNumber);
      if (tracks.isNotEmpty) {
        Logs.subtitle.log(
            "[SUBS] candidate '$candidate' matched ${tracks.length} tracks");
        return tracks;
      }
      Logs.subtitle.log("[SUBS] candidate '$candidate' had no results");
    }
    return [];
  }

  Future<ResolvedTitles> _resolveCandidates(
      int animeId, String? title, List<String> altTitles) async {
    if (animeId > 0) {
      final resolved = await AnilistTitleResolver.instance
          .resolveById(animeId, fallbackTitle: title);
      if (resolved.candidates.isNotEmpty) return resolved;
    }
    if (title != null && title.trim().isNotEmpty) {
      final resolved =
          await AnilistTitleResolver.instance.resolveByTitle(title);
      if (resolved.candidates.isNotEmpty) return resolved;
    }
    return ResolvedTitles(
      candidates: TitleNormalizer.candidateTitles(
        synonyms: altTitles,
        fallback: title,
      ),
    );
  }

  Future<List<SubtitleTrack>> _searchCandidate(
      String candidate, int episodeNumber) async {
    final results = await _api.searchMedia(candidate);
    if (results.isEmpty) return [];

    SubSourceSearchResult? best;
    double bestScore = 0;
    for (final r in results) {
      final score = TitleNormalizer.similarity(candidate, r.title);
      if (score > bestScore) {
        bestScore = score;
        best = r;
      }
    }
    Logs.subtitle.log(
        "[SUBS] best subsource match '${best?.title}' score=$bestScore");
    if (best == null || bestScore < 0.5) return [];

    final subs = await _api.getSubtitlesForResult(best);
    if (subs.isEmpty) return [];

    var filtered =
        subs.where((s) => s.releaseType != 'trailer').toList();

    if (episodeNumber > 0) {
      final epMatched = filtered
          .where((s) => _matchesEpisode(s.releaseInfo, episodeNumber))
          .toList();
      if (epMatched.isNotEmpty) filtered = epMatched;
    }

    final seen = <String>{};
    final tracks = <SubtitleTrack>[];
    for (final s in filtered) {
      final key = "${s.language}|${s.releaseInfo}";
      if (!seen.add(key)) continue;
      tracks.add(SubtitleTrack(
        language: s.language,
        url: "subsource:${s.link}",
        format: "zip",
        source: "SubSource",
        note: _releaseTag(s.releaseInfo),
        episode: _parseEpisode(s.releaseInfo),
      ));
      if (tracks.length >= 30) break;
    }
    return tracks;
  }

  bool _matchesEpisode(String releaseInfo, int episode) =>
      _parseEpisode(releaseInfo) == episode ||
      _episodePatterns(episode).any((p) => p.hasMatch(releaseInfo));

  List<RegExp> _episodePatterns(int episode) {
    final n = episode.toString();
    final padded = n.padLeft(2, '0');
    return [
      RegExp(r'(?:^|[^A-Za-z0-9])S\d{1,2}\s*E0*' + n + r'(?!\d)',
          caseSensitive: false),
      RegExp(r'\bE' + padded + r'\b', caseSensitive: false),
      RegExp(r'\bEP\s*0*' + n + r'\b', caseSensitive: false),
      RegExp(r'-\s*0*' + n + r'\b'),
      RegExp(r'\bepisode\s*0*' + n + r'\b', caseSensitive: false),
    ];
  }

  /// Episode number embedded in the release string ("S01E05", "EP 5",
  /// "Episode 05", "E05"), or null when nothing parses.
  int? _parseEpisode(String releaseInfo) {
    final patterns = [
      RegExp(r'(?:^|[^A-Za-z0-9])S\d{1,2}\s*E(\d{1,4})(?!\d)',
          caseSensitive: false),
      RegExp(r'\bEP\s*(\d{1,4})\b', caseSensitive: false),
      RegExp(r'\bepisode\s*(\d{1,4})\b', caseSensitive: false),
      RegExp(r'\bE(\d{2,4})\b', caseSensitive: false),
    ];
    for (final p in patterns) {
      final m = p.firstMatch(releaseInfo);
      if (m != null) {
        final n = int.tryParse(m.group(1)!);
        if (n != null && n > 0) return n;
      }
    }
    return null;
  }

  /// A short, human descriptor derived from the release string with the noisy
  /// resolution/codec tokens dropped — usually the release group. Returns null
  /// when nothing meaningful can be extracted.
  String? _releaseTag(String info) {
    final clean = info.trim();
    if (clean.isEmpty) return null;
    final group = RegExp(r'-([A-Za-z0-9][A-Za-z0-9.]{1,19})$').firstMatch(clean);
    if (group != null) {
      final tag = group.group(1)!.replaceAll('.', ' ').trim();
      if (tag.isNotEmpty &&
          !RegExp(r'^[0-9]+$').hasMatch(tag) &&
          !SubtitleLabels.isNoiseToken(tag)) {
        return tag;
      }
    }
    return null;
  }
}
