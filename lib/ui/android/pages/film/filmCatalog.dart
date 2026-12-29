import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';

enum FilmFilter { genre, country }

class FilmCatalog {
  FilmCatalog(
    this._repo, {
    required Future<bool> Function() isOnline,
    Lk21Genre? initialGenre,
    FilmSource? initialSource,
  }) : _initialGenreId = initialGenre?.genreId,
       _initialSource = initialSource {
    if (initialGenre != null) _filter = (FilmFilter.genre, initialGenre);
    pages = CatalogController<Lk21Film>(
      isOnline: isOnline,
      idOf: (film) => film.filmId,
      fetchPage: _fetch,
    );
  }

  final FilmRepository _repo;
  final String? _initialGenreId;
  final FilmSource? _initialSource;
  late final CatalogController<Lk21Film> pages;
  late final genres = CatalogOptions(_repo.genres);
  late final countries = CatalogOptions(_repo.countries);
  FilmSection _section = FilmSection.popular;
  (FilmFilter, Lk21Genre)? _filter;
  FilmHighlights? _highlights;

  FilmSection get section => _section;
  FilmFilter? get filter => _filter?.$1;
  Lk21Genre? get selected => _filter?.$2;
  bool get hasSpotlight => _filter == null &&
      _section != FilmSection.latest && _section != FilmSection.rating;

  FilmHighlights get highlights {
    final current = _highlights;
    final items = pages.items;
    if (current != null && identical(current._items, items) &&
        current._count == items.length) {
      return current;
    }
    return _highlights = FilmHighlights(items);
  }

  void selectSection(FilmSection section) {
    _section = section;
    _filter = null;
  }

  void selectFilter(FilmFilter filter, Lk21Genre value) {
    _filter = (filter, value);
  }

  Future<CatalogLoad> reload({bool fromCache = false}) {
    _highlights = null;
    return pages.reload(
      readCache: fromCache && _filter == null ? _readCache : null,
    );
  }

  Future<CatalogPage<Lk21Film>?> _readCache() async {
    final cached = await _repo.cached(_section);
    return cached == null ? null : _page(cached);
  }

  Future<CatalogPage<Lk21Film>> _fetch(int page, String? query) async {
    if (query != null) return _page(await _repo.search(query, page: page));
    final result = await switch (_filter) {
      (FilmFilter.country, final country) =>
        _repo.fetchCountry(country.genreId, page: page),
      (FilmFilter.genre, final genre) => _repo.fetchGenre(
        genre.genreId,
        page: page,
        onlySource: genre.genreId == _initialGenreId ? _initialSource : null,
      ),
      null => _repo.fetch(_section, page: page),
    };
    return _page(result);
  }

  static CatalogPage<Lk21Film> _page(Lk21PagedResult result) =>
      (items: result.items, hasNextPage: result.hasNextPage);
}

class FilmHighlights {
  FilmHighlights(this._items) : _count = _items.length;

  final List<Lk21Film> _items;
  final int _count;
  late final List<Lk21Film> hero = _chooseHero();
  late final List<Lk21Film> rest = _remaining();

  List<Lk21Film> _chooseHero() {
    final films = _items.where((f) => f.poster.trim().isNotEmpty).take(8).toList();
    films.length = switch (films.length) {
      8 => 5,
      >= 4 => 4,
      >= 2 => films.length,
      _ => 0,
    };
    return films;
  }

  List<Lk21Film> _remaining() {
    if (hero.isEmpty) return _items;
    final ids = hero.map((film) => film.filmId).toSet();
    return _items.where((film) => !ids.contains(film.filmId)).toList(growable: false);
  }
}
