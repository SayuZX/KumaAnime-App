import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/commons/extensions.dart';
import 'package:kumaanime/core/commons/genresAndTags.dart' as gt;
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogFilters.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/cards/genreTile.dart';

class AndroidGenresPage extends StatefulWidget {
  const AndroidGenresPage({super.key});

  @override
  State<AndroidGenresPage> createState() => _AndroidGenresPageState();
}

class _AndroidGenresPageState extends State<AndroidGenresPage> {
  List<String> _all = [];
  List<String> _filtered = [];
  bool _loading = true;
  bool _asc = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _fetch();
  }

  Future<void> _fetch() async {
    setState(() => _loading = true);
    try {
      final list = await AnilistQueries().fetchGenres();
      _all = list.isEmpty ? List.from(gt.genres) : list;
    } catch (_) {
      _all = List.from(gt.genres);
    }
    _apply();
    if (mounted) setState(() => _loading = false);
  }

  void _apply() {
    _all.sort((a, b) => _asc ? a.compareTo(b) : b.compareTo(a));
    final query = _query.toLowerCase().trim();
    _filtered = query.isEmpty
        ? _all
        : _all.where((g) => g.toLowerCase().contains(query)).toList();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: palette.background,
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: palette.accent,
        foregroundColor: palette.onAccent,
        icon: const AppIcon(
          AppIcons.filterHorizontal,
          size: AppIconSize.inline,
        ),
        label: Text(
          loc.genresFiltersButton,
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        onPressed: () =>
            AndroidRoutes.push(context, const AndroidGenreFilterPage()),
      ),
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          FluentLargeTitleBar(
            title: loc.genresTitle,
            showBack: true,
            bottomHeight: 58,
            actions: [
              AppIconButton(
                icon: _asc ? AppIcons.sortByUp01 : AppIcons.sortByDown01,
                tooltip: _asc
                    ? loc.genresSortAlphabeticalAsc
                    : loc.genresSortAlphabeticalDesc,
                onPressed: () => setState(() {
                  _asc = !_asc;
                  _apply();
                }),
              ),
            ],
            bottom: Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppSearchField(
                hint: loc.genresSearchPlaceholder,
                onChanged: (q) => setState(() {
                  _query = q;
                  _apply();
                }),
              ),
            ),
          ),
          if (_loading)
            SliverPadding(
              padding: const EdgeInsets.all(20),
              sliver: SliverGrid(
                gridDelegate: genreGrid(context),
                delegate: SliverChildBuilderDelegate(
                  (_, __) => const ShimmerBox(radius: AppRadius.md),
                  childCount: 12,
                ),
              ),
            )
          else if (_filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: AndroidStateView(
                kind: AndroidStateKind.noResults,
                body: loc.genresNoResults,
              ),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                MediaQuery.paddingOf(context).bottom + 90,
              ),
              sliver: SliverGrid(
                gridDelegate: genreGrid(context),
                delegate: SliverChildBuilderDelegate((context, i) {
                  final g = _filtered[i];
                  return GenreTile(
                    genre: g,
                    onTap: () => AndroidRoutes.push(
                      context,
                      AndroidGenreListPage(genre: g),
                    ),
                  );
                }, childCount: _filtered.length),
              ),
            ),
        ],
      ),
    );
  }
}

String friendlySort(AnilistSortType t) =>
    t.value.split("_").map((e) => e.toLowerCase().capitalize()).join(" ");

class AndroidGenreListPage extends StatefulWidget {
  final String genre;
  final bool isTag;
  const AndroidGenreListPage({
    super.key,
    required this.genre,
    this.isTag = false,
  });

  @override
  State<AndroidGenreListPage> createState() => _AndroidGenreListPageState();
}

class _AndroidGenreListPageState extends State<AndroidGenreListPage> {
  final _scroll = ScrollController();
  final List<AnimeCardData> _items = [];
  AnilistSortType _sort = AnilistSortType.trendingDesc;
  int _page = 1;
  bool _loading = true;
  bool _more = false;
  bool _hasMore = true;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 300 &&
          !_more &&
          _hasMore &&
          !_loading) {
        _fetch(loadMore: true);
      }
    });
    _fetch();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _fetch({bool loadMore = false, bool reset = false}) async {
    if (reset) {
      setState(() {
        _page = 1;
        _items.clear();
        _loading = true;
        _error = false;
        _hasMore = true;
      });
    } else if (loadMore) {
      setState(() => _more = true);
    } else {
      setState(() => _loading = true);
    }
    final sort = _sort;
    try {
      final res = await AnilistQueries().advancedSearch(
        genres: widget.isTag ? [] : [widget.genre],
        tags: widget.isTag ? [widget.genre] : [],
        page: _page,
        sort: sort,
      );
      if (!mounted || sort != _sort) return;
      setState(() {
        if (res.isEmpty) {
          _hasMore = false;
        } else {
          _items.addAll(res);
          _page++;
        }
        _loading = false;
        _more = false;
        _error = false;
      });
    } catch (_) {
      if (!mounted || sort != _sort) return;
      setState(() {
        _error = _items.isEmpty;
        _loading = false;
        _more = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final barHeight =
        AppSpacing.sm +
        (MediaQuery.textScalerOf(context).scale(14) * 1.4 + 20).clamp(
          48.0,
          double.infinity,
        );
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: CustomScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          FluentLargeTitleBar(
            title: widget.genre,
            showBack: true,
            bottomHeight: barHeight,
            bottom: Padding(
              padding: const EdgeInsets.only(bottom: AppSpacing.sm),
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.symmetric(horizontal: gutter),
                itemCount: AnilistSortType.values.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (context, i) {
                  final t = AnilistSortType.values[i];
                  return FluentChip(
                    label: friendlySort(t),
                    selected: t == _sort,
                    onTap: () {
                      if (t == _sort) return;
                      _sort = t;
                      _fetch(reset: true);
                      if (_scroll.hasClients) _scroll.jumpTo(0);
                    },
                  );
                },
              ),
            ),
          ),
          if (_loading)
            const CatalogSliverSkeleton()
          else if (_error)
            SliverFillRemaining(
              hasScrollBody: false,
              child: AndroidStateView.error(
                onAction: () => _fetch(reset: true),
              ),
            )
          else if (_items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: AndroidStateView.empty(body: loc.genreAnimeNoResults),
            )
          else
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                20,
                8,
                20,
                MediaQuery.paddingOf(context).bottom + 24,
              ),
              sliver: SliverGrid(
                gridDelegate: CatalogGrid(context, metadata: false),
                delegate: SliverChildBuilderDelegate((context, i) {
                  final it = _items[i];
                  return AndroidPosterCard(
                    id: it.id,
                    title: pickTitle(it.title),
                    cover: it.cover,
                    rating: it.rating,
                    badgeText: it.status == "RELEASING"
                        ? loc.subIndoOngoing
                        : null,
                  );
                }, childCount: _items.length),
              ),
            ),
          if (_more)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Center(
                  child: SizedBox(width: 22, height: 22, child: AppLoading()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class AndroidGenreFilterPage extends StatefulWidget {
  const AndroidGenreFilterPage({super.key});

  @override
  State<AndroidGenreFilterPage> createState() => _AndroidGenreFilterPageState();
}

class _AndroidGenreFilterPageState extends State<AndroidGenreFilterPage> {
  final _scroll = ScrollController();
  CatalogFilters _filters = const CatalogFilters();
  bool _hasMore = true;
  bool _failed = false;
  final List<AnimeCardData> _results = [];
  int _page = 1;
  bool _searching = false;
  bool _more = false;
  bool _searched = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300 &&
          _hasMore &&
          !_more &&
          !_searching &&
          _results.isNotEmpty) {
        _run(loadMore: true);
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _run({bool loadMore = false}) async {
    final filters = _filters;
    setState(() {
      _failed = false;
      _more = loadMore;
      _searching = !loadMore;
      if (!loadMore) {
        _results.clear();
        _page = 1;
      }
      _searched = filters.count > 0;
    });
    if (!_searched) {
      _searching = false;
      return;
    }
    try {
      final res = await AnilistQueries().advancedSearch(
        genres: filters.genres,
        tags: filters.tags,
        page: _page,
        ratingHigh: filters.rating.end.toInt(),
        ratingLow: filters.rating.start.toInt(),
        sort: filters.sort,
      );
      if (!mounted || filters != _filters) return;
      setState(() {
        _results.addAll(res);
        _hasMore = res.isNotEmpty;
        _page++;
        _searching = false;
        _more = false;
      });
    } catch (_) {
      if (!mounted || filters != _filters) return;
      setState(() {
        _failed = _results.isEmpty;
        _searching = false;
        _more = false;
      });
    }
  }

  Future<void> _openFilters() async {
    final filters = await _filters.edit(context, friendlySort);
    if (filters == null || !mounted) return;
    _filters = filters;
    final results = _run();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    await results;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final count = _filters.count;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.genresTabAdvanced,
        actions: [
          Badge.count(
            count: count,
            isLabelVisible: count > 0,
            backgroundColor: palette.accent,
            textColor: palette.onAccent,
            child: AppIconButton(
              icon: AppIcons.filterHorizontal,
              tooltip: loc.genresFilters,
              onPressed: _openFilters,
            ),
          ),
        ],
      ),
      body: !_searched
          ? AndroidStateView(
              kind: AndroidStateKind.empty,
              title: loc.genresApplyFiltersHint,
              actionLabel: loc.genresFiltersButton,
              onAction: _openFilters,
            )
          : _searching
          ? const CustomScrollView(slivers: [CatalogSliverSkeleton()])
          : _failed
          ? AndroidStateView.error(onAction: () => _run())
          : _results.isEmpty
          ? AndroidStateView(
              kind: AndroidStateKind.noResults,
              body: loc.genresNoMatches,
            )
          : CustomScrollView(
              controller: _scroll,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.paddingOf(context).bottom + 24,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: CatalogGrid(context, metadata: false),
                    delegate: SliverChildBuilderDelegate((context, i) {
                      final it = _results[i];
                      return AndroidPosterCard(
                        id: it.id,
                        title: pickTitle(it.title),
                        cover: it.cover,
                        rating: it.rating,
                        badgeText: it.status == "RELEASING"
                            ? loc.subIndoOngoing
                            : null,
                      );
                    }, childCount: _results.length),
                  ),
                ),
                if (_more)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: AppLoading(),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}
