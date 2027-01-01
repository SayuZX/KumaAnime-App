import 'dart:async';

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
  audio,
  favorites,
  history,
  playlists,
  search;

  const MusicSection([this.query]);
  final String? query;
}

typedef MusicSelection = ({
  MusicSection shelf,
  String? query,
  MusicSearchFilter filter,
  Future<List<MusicTrack>>? results,
  Future<List<MusicShelf>>? homeShelves,
  Future<MusicSearchResult>? richSearch,
  bool loadingMore,
  Object? pageError,
});

class MusicDiscoveryController extends ValueNotifier<MusicSelection> {
  MusicDiscoveryController(this._repository, {this.onSearch})
    : super(_browse(_repository, MusicSection.trending)) {
    _rememberChart();
  }

  final MusicRepository _repository;
  final ValueChanged<MusicSearchResult>? onSearch;
  final suggestions = ValueNotifier<List<String>>(const []);
  final _chart = ValueNotifier<List<MusicTrack>>(const []);
  DateTime? _received;
  int _chartRequest = 0;
  Listenable get chart => _chart;
  List<MusicTrack> get indonesia =>
      _received != null &&
          DateTime.now().difference(_received!) < const Duration(minutes: 5)
      ? _chart.value
      : const [];

  void _rememberChart() {
    final request = ++_chartRequest;
    value.results!.then((tracks) {
      if (request != _chartRequest) return;
      _received = DateTime.now();
      _chart.value = tracks;
    }).ignore();
  }

  Timer? _debounce;
  Completer<void>? _abort;
  Completer<MusicSearchResult>? _waiting;
  MusicSearchResult? _loaded;
  final _usedTokens = <String>{};

  void edit(String text) => _select(MusicSection.search, text, typing: true);

  void select(MusicSection shelf, String text, {MusicSearchFilter? filter}) =>
      _select(shelf, text, filter: filter);

  void refresh(String text) =>
      _select(value.shelf, text, filter: value.filter, refresh: true);

  void _select(
    MusicSection shelf,
    String text, {
    MusicSearchFilter? filter,
    bool typing = false,
    bool refresh = false,
  }) {
    final query = text.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (shelf == MusicSection.search && query.isEmpty)
      shelf = MusicSection.trending;
    final searching = shelf == MusicSection.search;
    final nextFilter =
        filter ??
        (searching && value.shelf == shelf
            ? value.filter
            : MusicSearchFilter.all);
    if (!typing) suggestions.value = const [];
    if (!refresh &&
        value.shelf == shelf &&
        value.filter == nextFilter &&
        (!searching || value.query == query) &&
        (typing || _debounce == null))
      return;
    _cancel();
    suggestions.value = const [];
    if (!searching) {
      value = _browse(_repository, shelf, refresh: refresh);
      if (shelf == MusicSection.trending) _rememberChart();
      return;
    }
    final abort = _abort = Completer<void>();
    final waiting = _waiting = Completer<MusicSearchResult>();
    waiting.future.ignore();
    value = (
      shelf: shelf,
      query: query,
      filter: nextFilter,
      results: null,
      homeShelves: null,
      richSearch: waiting.future,
      loadingMore: false,
      pageError: null,
    );
    void search() {
      _debounce = null;
      _waiting = null;
      if (typing && query.length >= 2) {
        unawaited(_suggest(query, abort));
      }
      waiting.complete(
        _repository
            .searchAll(
              query,
              filter: nextFilter,
              refresh: refresh,
              abortTrigger: abort.future,
            )
            .then((result) {
              if (abort == _abort) {
                _loaded = result;
                if (!refresh) onSearch?.call(result);
              }
              return result;
            }),
      );
    }

    if (typing) {
      _debounce = Timer(const Duration(milliseconds: 300), search);
    } else {
      search();
    }
  }

  Future<void> _suggest(String query, Completer<void> abort) async {
    final items = await _repository.searchSuggestions(query);
    if (abort == _abort) suggestions.value = items;
  }

  Future<void> loadMore() async {
    final previous = _loaded;
    final token = previous?.nextPageToken;
    final abort = _abort;
    if (abort == null ||
        previous == null ||
        token == null ||
        token.isEmpty ||
        value.loadingMore ||
        !_usedTokens.add(token))
      return;
    final before = value;
    MusicSelection page({
      Future<MusicSearchResult>? data,
      bool loading = false,
      Object? error,
    }) => (
      shelf: before.shelf,
      query: before.query,
      filter: before.filter,
      results: null,
      homeShelves: null,
      richSearch: data ?? before.richSearch,
      loadingMore: loading,
      pageError: error,
    );
    value = page(loading: true);
    try {
      final next = await _repository.searchAll(
        before.query!,
        filter: before.filter,
        pageToken: token,
        abortTrigger: abort.future,
      );
      if (abort != _abort) return;
      final merged = _merge(previous, next);
      _loaded = merged;
      value = page(data: SynchronousFuture(merged));
    } on Exception catch (error) {
      if (abort != _abort) return;
      _usedTokens.remove(token);
      value = page(error: error);
    }
  }

  MusicSearchResult _merge(MusicSearchResult a, MusicSearchResult b) {
    List<T> unique<T>(List<T> first, List<T> second, String Function(T) key) {
      if (second.isEmpty) return first;
      final seen = <String>{};
      return [
        for (final item in first.followedBy(second))
          if (seen.add(key(item))) item,
      ];
    }

    return MusicSearchResult(
      query: a.query,
      songs: unique(a.songs, b.songs, (t) => t.id),
      videos: unique(a.videos, b.videos, (t) => t.id),
      rankedTracks: unique(a.allTracks, b.allTracks, (t) => t.id),
      albums: unique(a.albums, b.albums, (t) => t.id),
      artists: unique(a.artists, b.artists, (t) => t.id),
      playlists: unique(a.playlists, b.playlists, (t) => t.id),
      nextPageToken: _usedTokens.contains(b.nextPageToken)
          ? null
          : b.nextPageToken,
    );
  }

  void _cancel() {
    _debounce?.cancel();
    _debounce = null;
    _waiting?.complete(MusicSearchResult(query: value.query!));
    _waiting = null;
    _abort?.complete();
    _abort = null;
    _loaded = null;
    _usedTokens.clear();
  }

  @override
  void dispose() {
    _cancel();
    _chartRequest++;
    _chart.dispose();
    suggestions.dispose();
    super.dispose();
  }

  static MusicSelection _browse(
    MusicRepository repository,
    MusicSection shelf, {
    bool refresh = false,
  }) {
    final query = shelf.query;
    final results = query == null
        ? null
        : repository.loadShelfTracks(query, refresh: refresh);
    final shelves = shelf == MusicSection.explore
        ? repository.loadExploreShelves(refresh: refresh)
        : null;
    // Cached failures can complete before FutureBuilder mounts.
    results?.ignore();
    shelves?.ignore();
    return (
      shelf: shelf,
      query: query,
      filter: MusicSearchFilter.all,
      results: results,
      homeShelves: shelves,
      richSearch: null,
      loadingMore: false,
      pageError: null,
    );
  }
}
