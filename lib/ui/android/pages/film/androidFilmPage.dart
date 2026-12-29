import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/lk21Types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/logic/filmRepository.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmCard.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmDetailPage.dart';
import 'package:kumaanime/ui/android/pages/film/androidFilmSections.dart';
import 'package:kumaanime/ui/android/pages/film/filmCatalog.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogFeed.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/offlineState.dart';

class AndroidFilmPage extends StatefulWidget {
  final Lk21Genre? initialGenre;
  final FilmSource? initialSource;

  const AndroidFilmPage({super.key, this.initialGenre, this.initialSource});

  @override
  State<AndroidFilmPage> createState() => _AndroidFilmPageState();
}

class _AndroidFilmPageState extends State<AndroidFilmPage> {
  late final _catalog = FilmCatalog(
    FilmRepository.instance,
    isOnline: NetworkCheck.isOnline,
    initialGenre: widget.initialGenre,
    initialSource: widget.initialSource,
  );
  final _scroll = ScrollController();
  final _spotlight = PageController();
  final _searchCtrl = TextEditingController();
  final _spotlightPage = ValueNotifier(0);
  bool _showSearch = false;
  bool _openingFilter = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _initialLoad();
  }

  @override
  void dispose() {
    _catalog.pages.dispose();
    _spotlightPage.dispose();
    _spotlight.dispose();
    _scroll.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _scroll.position.extentAfter > 400) return;
    final pages = _catalog.pages;
    if (pages.hasNextPage && !pages.loadingMore.value) pages.loadMore();
  }

  String _failureMessage(AppLocalizations loc, Object error) =>
      FilmRepository.isSourceUnavailable(error)
      ? loc.filmSourceUnavailable
      : loc.filmLoadError;

  Future<void> _initialLoad() async {
    final result = await _catalog.reload(fromCache: true);
    if (!mounted || result == CatalogLoad.superseded) return;
    _catalog.genres.load().ignore();
    _catalog.countries.load().ignore();
  }

  Future<void> _refresh() async {
    if (_catalog.pages.query case final query?) return _search(query);
    _spotlightPage.value = 0;
    await _catalog.reload();
  }

  void _selectSection(FilmSection section) {
    if (section == _catalog.section && _catalog.filter == null) return;
    _catalog.selectSection(section);
    _initialLoad();
    _resetView();
  }

  void _resetView() {
    setState(() => _showSearch = false);
    _searchCtrl.clear();
    _spotlightPage.value = 0;
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _toggleSearch() {
    setState(() => _showSearch = !_showSearch);
    if (_showSearch) return;
    _searchCtrl.clear();
    _catalog.pages.clearSearch();
  }

  Future<void> _showFilter(FilmFilter filter) async {
    if (_openingFilter) return;
    final loc = AppLocalizations.of(context);
    final country = filter == FilmFilter.country;
    final options = country ? _catalog.countries : _catalog.genres;
    _openingFilter = true;
    final List<Lk21Genre> list;
    try {
      list = await options.load();
    } catch (error) {
      if (mounted) AppNotification.error(_failureMessage(loc, error));
      return;
    } finally {
      _openingFilter = false;
    }
    if (!mounted) return;
    if (country && list.isEmpty) {
      AppNotification.info(loc.filmCountryEmpty);
      return;
    }
    await AppBottomSheet.show<void>(
      context,
      title: country ? loc.filmCountryTitle : loc.filmGenres,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final value in list)
            FluentChip(
              label: value.title,
              selected: _catalog.filter == filter &&
                  _catalog.selected?.genreId == value.genreId,
              onTap: () {
                Navigator.pop(context);
                _catalog.selectFilter(filter, value);
                _catalog.reload();
                _resetView();
              },
            ),
        ],
      ),
    );
  }

  Future<void> _search(String query) {
    final search = _catalog.pages.search(query);
    if (query.trim().isNotEmpty && _scroll.hasClients && _scroll.offset > 0) {
      _scroll.jumpTo(0);
    }
    return search;
  }

  void _open(Lk21Film film) {
    AndroidRoutes.push(
      context,
      AndroidFilmDetailPage(
        filmId: film.filmId,
        fallbackTitle: film.title,
        sourceHint: FilmRepository.sourceOf(film),
      ),
    );
  }

  double get _gutter => AppSpacing.gutter(MediaQuery.sizeOf(context).width);

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final barHeight = (scaler.scale(15) * 1.4 + 36).clamp(
      60.0,
      double.infinity,
    );
    final tabsHeight = (scaler.scale(13) * 1.3 + 24).clamp(
      56.0,
      double.infinity,
    );
    return Scaffold(
      appBar: AppBar(
        foregroundColor: palette.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: barHeight,
        titleSpacing: 0,
        title: _showSearch
            ? AppSearchField(
                controller: _searchCtrl,
                autofocus: true,
                hint: loc.filmSearchHint,
                margin: EdgeInsets.zero,
                onChanged: (query) {
                  if (_showSearch && query.trim() != _catalog.pages.query) {
                    _search(query);
                  }
                },
                onSubmitted: _search,
              )
            : Text(
                loc.filmTitle,
                style: palette.typography.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        actions: [
          IconButton(
            tooltip: _showSearch ? loc.langCancel : loc.filmSearchHint,
            onPressed: _toggleSearch,
            icon: AppSwap(
              child: AppIcon(
                _showSearch ? AppIcons.cancel01 : AppIcons.search01,
                key: ValueKey(_showSearch),
                size: AppIconSize.md,
                color: palette.text,
              ),
            ),
          ),
          if (!_showSearch) ...[
            AppIconButton(
              icon: AppIcons.grid,
              tooltip: loc.filmGenres,
              onPressed: () => _showFilter(FilmFilter.genre),
            ),
            AppIconButton(
              icon: AppIcons.globe02,
              tooltip: loc.filmCountries,
              onPressed: () => _showFilter(FilmFilter.country),
            ),
          ],
          const SizedBox(width: AppSpacing.xs),
        ],
        bottom: _showSearch
            ? null
            : PreferredSize(
                preferredSize: Size.fromHeight(tabsHeight),
                child: SizedBox(
                  height: tabsHeight,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: EdgeInsets.fromLTRB(
                      _gutter,
                      0,
                      _gutter,
                      AppSpacing.sm,
                    ),
                    itemCount: FilmSection.values.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(width: AppSpacing.sm),
                    itemBuilder: (context, index) {
                      final section = FilmSection.values[index];
                      return FluentChip(
                        label: _sectionLabel(loc, section),
                        selected: _catalog.filter == null && _catalog.section == section,
                        onTap: () => _selectSection(section),
                      );
                    },
                  ),
                ),
              ),
      ),
      body: CatalogFeed<Lk21Film>(
        pages: _catalog.pages,
        scroll: _scroll,
        onRefresh: _refresh,
        onCancel: _toggleSearch,
        emptyMessage: loc.filmEmpty,
        errorMessage: (error) => _failureMessage(loc, error),
        film: true,
        hasSpotlight: _catalog.hasSpotlight,
        filter: _catalog.selected == null
            ? null
            : FilmFilterBar(
                label: _catalog.selected!.title,
                icon: _catalog.filter == FilmFilter.country
                    ? AppIcons.globe02
                    : AppIcons.grid,
                onClear: () => _selectSection(_catalog.section),
              ),
        content: (items, query) => _bodySlivers(loc, items, query),
      ),
    );
  }

  String _sectionLabel(AppLocalizations loc, FilmSection section) => switch (section) {
    FilmSection.featured => loc.filmFeatured,
    FilmSection.latest => loc.filmLatest,
    FilmSection.popular => loc.filmPopular,
    FilmSection.rating => loc.filmTopRated,
    FilmSection.release => loc.filmRelease,
  };

  List<Widget> _bodySlivers(
    AppLocalizations loc,
    List<Lk21Film> items,
    String? query,
  ) {
    final section = _catalog.section;
    final label = _sectionLabel(loc, section);
    if (query != null) return [_heading('“$query”'), _bigGrid(items)];
    if (_catalog.filter != null) {
      return [_heading(loc.filmAllTitles), _bigGrid(items)];
    }
    if (items.length < 3) return [_heading(label), _bigGrid(items)];
    if (section == FilmSection.latest) {
      return [
        _heading(loc.filmJustAdded),
        SliverToBoxAdapter(
          child: FilmPosterRail(
            films: items.length <= 10 ? items : items.sublist(0, 10),
            onOpen: _open,
          ),
        ),
        if (items.length > 10) ...[
          _heading(loc.filmAllTitles),
          _rows(items, offset: 10),
        ],
      ];
    }
    if (section == FilmSection.rating) {
      return [
        _heading(loc.filmHighestRated),
        _rows(items, ranked: true),
        if (items.length > 5) ...[
          _heading(loc.filmAllTitles),
          _bigGrid(items, offset: 5),
        ],
      ];
    }

    final highlights = _catalog.highlights;
    final hero = highlights.hero;
    final rest = highlights.rest;
    return [
      if (hero.isNotEmpty) SliverToBoxAdapter(child: _hero(hero)),
      if (rest.isNotEmpty)
        if (section == FilmSection.popular) ...[
          _heading(loc.filmTopTen(label)),
          SliverToBoxAdapter(child: FilmRankRail(films: rest, onOpen: _open)),
          if (rest.length > 10) ...[
            _heading(loc.filmAllTitles),
            _bigGrid(rest, offset: 10),
          ],
        ] else if (section == FilmSection.release) ...[
          _heading(label),
          _rows(rest),
        ] else ...[
          _heading(loc.filmAllTitles),
          _bigGrid(rest),
        ],
    ];
  }

  Widget _heading(String title) =>
      SliverToBoxAdapter(child: FilmSectionHeader(title: title));

  Widget _hero(List<Lk21Film> films) => ValueListenableBuilder<int>(
    valueListenable: _spotlightPage,
    builder: (context, page, _) => FilmHero(
      films: films,
      controller: _spotlight,
      page: page.clamp(0, films.length - 1),
      onPageChanged: (index) => _spotlightPage.value = index,
      onOpen: _open,
    ),
  );

  Widget _rows(List<Lk21Film> items, {int offset = 0, bool ranked = false}) =>
      SliverList.builder(
        itemCount: ranked ? items.length.clamp(0, 5) : items.length - offset,
        itemBuilder: (_, i) {
          final film = items[i + offset];
          final row = FilmListRow(
            film: film,
            rank: ranked ? i : null,
            onTap: () => _open(film),
          );
          return i < 5 ? AppEntrance(index: i, child: row) : row;
        },
      );

  Widget _bigGrid(List<Lk21Film> items, {int offset = 0}) =>
      CatalogCardGrid<Lk21Film>(
        items: items,
        offset: offset,
        film: true,
        card: (film) => AndroidFilmCard(film: film, onTap: () => _open(film)),
      );
}
