import 'package:kumaanime/core/anime/providers/providerDetails.dart';
import 'package:kumaanime/core/anime/providers/sourceMatch.dart';
import 'package:kumaanime/core/anime/providers/types.dart';
import 'package:kumaanime/core/commons/titleNormalizer.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/sources.dart';

const String origin = 'lib/ui/models/bottomSheets/serverSelectionSheet.dart';

Future<List<VideoStream>> _resolveProviderStreams(
  SourceManager src,
  ProviderDetails source,
  List<String> titles,
  int targetEpNum,
  bool dub,
) async {
  src.useInbuiltProviders = source.version == "0.0.0.0";

  final batches = <List<Map<String, String?>>>[];
  for (final title in titles) {
    if (title.trim().isEmpty) continue;
    final results = await src.searchInSource(source.identifier, title);
    if (results.isNotEmpty) batches.add(results);
  }
  final results = SourceSearchMatcher.mergeResults(batches);
  if (results.isEmpty) return [];

  final match = SourceSearchMatcher.confidentMatch(results, titles);
  final alias = match?.result['alias']?.trim();
  if (alias == null || alias.isEmpty) return [];

  final episodes =
      await src.getAnimeEpisodes(source.identifier, alias, dub: dub);
  if (episodes.isEmpty) return [];

  final matchingEpisodes = episodes
      .where((episode) => episode.episodeNumber == targetEpNum)
      .toList();
  if (matchingEpisodes.length != 1) return [];
  final ep = matchingEpisodes.single;
  final context = ep.streamContext;
  if (context == null) return [];

  final collected = <VideoStream>[];
  final seen = <String>{};
  await src.getStreams(
    source.identifier,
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

Stream<List<VideoStream>> aggregateServers(
    InfoProvider provider, int episodeIndex) async* {
  final src = provider.sourceManager;
  final titles = TitleNormalizer.candidateTitles(
    title: provider.data.title,
    synonyms: provider.data.synonyms.map((value) => value?.toString()).toList(),
  ).take(5).toList(growable: false);
  if (titles.isEmpty) return;
  final targetEpNum = provider.epLinks[episodeIndex].episodeNumber;
  final dub = provider.preferDubs;

  final selectedId =
      provider.selectedSource.identifier.replaceAll("_inbuilt", "");
  const nonAnimeOrDead = {'lk21', 'pencurimovie', 'cyberfort', 'anidb'};
  final seen = <String>{selectedId, ...nonAnimeOrDead};
  final others = src.inbuiltSources
      .where((s) => seen.add(s.identifier.replaceAll("_inbuilt", "").toLowerCase()))
      .toList();

  final results = await Future.wait(others.map((source) async {
    try {
      return await _resolveProviderStreams(src, source, titles, targetEpNum, dub)
          .timeout(const Duration(seconds: 15));
    } catch (_) {
      return const <VideoStream>[];
    }
  }));

  for (final streams in results) {
    if (streams.isNotEmpty) yield streams;
  }
}
