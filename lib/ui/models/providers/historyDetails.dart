import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/types.dart';

/// The episode picker can resolve sources from the saved title before optional
/// catalog details arrive, or when the metadata service is unavailable.
final class HistoryDetails extends DatabaseInfo {
  HistoryDetails(WatchHistoryEntry entry)
    : title = {'english': entry.title},
      cover = entry.coverImage,
      rating = entry.rating,
      episodes = entry.totalEpisodes;

  @override
  final Map<String, String?> title;
  @override
  final String cover;
  @override
  final int? episodes;
  @override
  final double? rating;
  @override
  String get type => 'ANIME';
  @override
  String get duration => '';
  @override
  String? get banner => null;
  @override
  String? get format => null;
  @override
  String? get status => null;
  @override
  String? get synopsis => null;
  @override
  Map<String, String?> get aired => const {};
  @override
  List<String> get genres => const [];
  @override
  List<Map<String, dynamic>> get characters => const [];
  @override
  List<String?> get studios => const [];
  @override
  List<Object?> get synonyms => const [];
  @override
  List<AlternateDatabaseId> get alternateDatabases => const [];
  @override
  List<DatabaseRelatedRecommendation> get related => const [];
  @override
  List<DatabaseRelatedRecommendation> get recommended => const [];
}
