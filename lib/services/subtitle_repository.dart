import 'package:kumaanime/core/commons/enums/contentKind.dart';

import 'package:kumaanime/models/subtitle.dart';

abstract class SubtitleRepository {
  Future<List<SubtitleTrack>> fetchSubtitleTracks(
    int animeId,
    int episodeNumber, {
    String? title,
    List<String> altTitles = const [],
    ContentKind contentKind = ContentKind.anime,
  });
}
