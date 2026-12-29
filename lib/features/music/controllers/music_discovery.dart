import 'package:flutter/foundation.dart';
import 'package:kumaanime/core/music/catalog.dart';
import 'package:kumaanime/core/music/models/music_models.dart';
import 'package:kumaanime/core/music/repositories/music_repository.dart';

enum MusicSection {
  trending(''),
  soundtrack('anime ost'),
  opening('anime opening'),
  ending('anime ending'),
  explore,
  favorites,
  history,
  playlists,
  search;

  const MusicSection([this.query]);
  final String? query;
}

typedef MusicSelection = ({
  MusicSection shelf,
  MusicSourceType source,
  String? query,
  MusicSearchFilter filter,
  Future<List<MusicTrack>>? results,
  Future<List<MusicShelf>>? homeShelves,
  Future<MusicSearchResult>? richSearch,
});

class MusicDiscoveryController extends ValueNotifier<MusicSelection> {
  MusicDiscoveryController(this._repository)
    : super(_load(_repository, MusicSection.trending, MusicSourceType.youtube));

  final MusicRepository _repository;

  void select(MusicSection shelf, String text, {MusicSearchFilter? filter}) {
    final current = value;
    final searching = shelf == MusicSection.search;
    final nextFilter =
        filter ??
        (searching && current.shelf == shelf
            ? current.filter
            : MusicSearchFilter.all);
    if (current.shelf == shelf &&
        current.filter == nextFilter &&
        (!searching || current.query == text.trim())) {
      return;
    }
    value = _load(
      _repository,
      shelf,
      current.source,
      text: text,
      filter: nextFilter,
    );
  }

  void changeSource(MusicSourceType source, String text) {
    if (value.source == source) return;
    final shelf = text.trim().isEmpty ? value.shelf : MusicSection.search;
    value = _load(_repository, shelf, source, text: text);
  }

  void refresh(String text) {
    value = _load(
      _repository,
      value.shelf,
      value.source,
      text: text,
      filter: value.filter,
      refresh: true,
    );
  }

  static MusicSelection _load(
    MusicRepository repository,
    MusicSection shelf,
    MusicSourceType source, {
    String text = '',
    MusicSearchFilter filter = MusicSearchFilter.all,
    bool refresh = false,
  }) {
    final query = shelf == MusicSection.search ? text.trim() : shelf.query;
    Future<List<MusicTrack>>? results;
    Future<List<MusicShelf>>? homeShelves;
    Future<MusicSearchResult>? richSearch;

    if (shelf == MusicSection.explore) {
      homeShelves = repository.loadExploreShelves(
        source: source,
        refresh: refresh,
      );
    } else if (shelf == MusicSection.search && query != null) {
      if (query.isEmpty) {
        return _load(
          repository,
          MusicSection.trending,
          source,
          refresh: refresh,
        );
      }
      richSearch = repository.searchAll(
        query,
        source: source,
        filter: filter,
        refresh: refresh,
      );
    } else if (query != null) {
      results = repository.loadShelfTracks(
        query,
        source: source,
        refresh: refresh,
      );
    }

    // Cached failures can complete before FutureBuilder mounts. Keep the
    // original future so the error and retry action are still shown.
    (results ?? homeShelves ?? richSearch)?.ignore();
    return (
      shelf: shelf,
      source: source,
      query: query,
      filter: filter,
      results: results,
      homeShelves: homeShelves,
      richSearch: richSearch,
    );
  }
}
