import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/englishSource.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/data/subIndoWatched.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/database.dart';
import 'package:kumaanime/core/database/handler/handler.dart';
import 'package:kumaanime/core/database/types.dart';

class SubIndoDetails extends ChangeNotifier {
  SubIndoDetails(this.source, this.animeId) {
    WatchHistory.instance.revision.addListener(reloadWatched);
  }

  final AnimeLangSource source;
  final String animeId;
  late final watchKey = '${source.watchedNamespace}:$animeId';
  SubIndoAnimeDetail? detail;
  DatabaseInfo? enriched;
  Set<int> watched = const {};
  int? lastWatched;
  bool loading = false;
  bool _disposed = false;
  int _progressRequest = 0;

  String get synopsis {
    final text = detail!.synopsis;
    return text.trim().isNotEmpty ? text : enriched?.synopsis ?? '';
  }

  Future<void> load() async {
    if (loading || _disposed) return;
    loading = true;
    notifyListeners();
    try {
      if (source case final EnglishSource english) {
        final saved = await WatchHistory.instance.find(
          WatchHistory.sourceKey(watchKey),
        );
        if (_disposed) return;
        if (saved != null && (saved.totalEpisodes ?? saved.episode ?? 0) > 0) {
          await reloadWatched();
          if (_disposed) return;
          detail = english.savedDetail(animeId, saved);
          loading = false;
          notifyListeners();
        }
      }
      final result = await source.getDetail(animeId);
      if (_disposed) return;
      await reloadWatched();
      if (_disposed) return;
      detail = result;
      _enrich(result);
    } on Exception {
      // Existing local episode links remain playable without catalog metadata.
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> reloadWatched() async {
    if (_disposed) return;
    final request = ++_progressRequest;
    final (episodes, last) = await SubIndoWatched.progress(watchKey);
    if (_disposed || request != _progressRequest) return;
    if (last == lastWatched && setEquals(episodes, watched)) return;
    watched = episodes;
    lastWatched = last;
    if (!loading) notifyListeners();
  }

  Future<void> _enrich(SubIndoAnimeDetail anime) async {
    try {
      final handler = DatabaseHandler(database: Databases.anilist);
      final japanese = anime.japanese?.trim() ?? '';
      final primary = japanese.isEmpty ? anime.title : japanese;
      var results = await handler.search(primary);
      if (_disposed) return;
      if (results.isEmpty && primary != anime.title) {
        results = await handler.search(anime.title);
      }
      if (_disposed || results.isEmpty) return;
      final info = await handler.getAnimeInfo(results.first.id);
      if (_disposed || detail != anime) return;
      enriched = info;
      notifyListeners();
    } catch (_) {
      // Provider details remain usable without optional AniList metadata.
    }
  }

  @override
  void dispose() {
    WatchHistory.instance.revision.removeListener(reloadWatched);
    _disposed = true;
    super.dispose();
  }
}
