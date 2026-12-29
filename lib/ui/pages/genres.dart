import 'package:kumaanime/ui/models/widgets/cards/catalogFilters.dart';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/kumaSecureAssetBundle.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/extensions.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/ui/models/widgets/cards/genreTile.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/pages/genre_anime_list.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/core/commons/genresAndTags.dart';

class GenresPage extends StatefulWidget {
  final bool isTab;
  const GenresPage({super.key, this.isTab = false});

  @override
  State<GenresPage> createState() => _GenresPageState();
}

class _GenresPageState extends State<GenresPage> with SingleTickerProviderStateMixin {
  // --- Genres Grid State ---
  final TextEditingController _searchController = TextEditingController();
  List<String> _allGenres = [];
  List<String> _filteredGenres = [];
  bool _isLoadingGenres = true;
  bool _isAscending = true;

  CatalogFilters _filters = const CatalogFilters();
  bool get _showAdvancedResults => _filters.count > 0;
  bool _failed = false;
  final List<AnimeCardData> _results = [];
  bool _hasMore = true;

  int currentLoadedPage = 1;

  bool _searchingAdvanced = false;
  bool _isAdvancedLazyLoading = false;
  bool _firstSearchDone = false;

  final ScrollController _advancedScrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    // Genres Grid init
    _fetchGenres();
    _searchController.addListener(_onSearchChanged);

    // Advanced Search init
    _advancedScrollController.addListener(_advancedScrollListener);
  }

  @override
  void dispose() {
    _searchController.dispose();
    _advancedScrollController.dispose();
    super.dispose();
  }

  // --- Genres Grid Logic ---
  Future<void> _fetchGenres() async {
    setState(() {
      _isLoadingGenres = true;
    });

    try {
      final genresList = await AnilistQueries().fetchGenres();
      if (genresList.isEmpty) {
        _allGenres = List.from(genres);
      } else {
        _allGenres = genresList;
      }
    } catch (e) {
      _allGenres = List.from(genres);
    }

    _sortGenres();

    if (mounted) {
      setState(() {
        _isLoadingGenres = false;
        final query = _searchController.text.toLowerCase();
        _filteredGenres = _allGenres.where((g) => g.toLowerCase().contains(query)).toList();
      });
    }
  }

  void _onSearchChanged() {
    final query = _searchController.text.toLowerCase();
    setState(() {
      _filteredGenres = _allGenres
          .where((genre) => genre.toLowerCase().contains(query))
          .toList();
    });
  }

  void _toggleSort() {
    setState(() {
      _isAscending = !_isAscending;
      _sortGenres();
      _filteredGenres.sort((a, b) => _isAscending ? a.compareTo(b) : b.compareTo(a));
    });
  }

  void _sortGenres() {
    _allGenres.sort((a, b) {
      if (_isAscending) {
        return a.compareTo(b);
      } else {
        return b.compareTo(a);
      }
    });
  }

  // --- Advanced Filter Logic ---
  static String _toFriendlyString(String input) {
    return input.split("_").map((e) => e.toLowerCase().capitalize()).join(" ");
  }

  void _advancedScrollListener() async {
    if (_advancedScrollController.position.pixels >= _advancedScrollController.position.maxScrollExtent - 300) {
      if (_hasMore && !_isAdvancedLazyLoading && !_searchingAdvanced && _firstSearchDone && _showAdvancedResults) {
        getAdvancedList(lazyLoaded: true);
      }
    }
  }

  Future<void> getAdvancedList({bool lazyLoaded = false}) async {
    if (!lazyLoaded) {
      currentLoadedPage = 1;
      _hasMore = true;
      _results.clear();
    }
    final filters = _filters;
    _failed = false;
    _isAdvancedLazyLoading = lazyLoaded;
    _firstSearchDone = true;
    try {
      setState(() {
        _searchingAdvanced = true;
      });
      final res = await AnilistQueries().advancedSearch(
        genres: filters.genres,
        tags: filters.tags,
        page: currentLoadedPage,
        ratingHigh: filters.rating.end.toInt(),
        ratingLow: filters.rating.start.toInt(),
        sort: filters.sort,
      );
      if (!mounted || filters != _filters) return;
      setState(() {
        _results.addAll(res);
        _hasMore = res.isNotEmpty;
        currentLoadedPage++;
        _searchingAdvanced = false;
        _isAdvancedLazyLoading = false;
      });
    } catch (err) {
      if (!mounted || filters != _filters) return;
      _failed = true;
      if (currentUserSettings?.showErrors ?? false) {
        AppNotification.error(err.toString());
      }
      setState(() {
        _searchingAdvanced = false;
        _isAdvancedLazyLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: Padding(
        padding: pagePadding(context),
        child: Column(
          children: [
            if (!widget.isTab) topRow(context, loc.genresTitle),
            _buildSearchBar(loc),
            Expanded(
              child: _showAdvancedResults
                  ? _buildAdvancedResults(loc)
                  : (_isLoadingGenres ? _buildSkeletonGrid() : _buildGenresGrid(loc)),
            ),
          ],
        ),
      ),
    );
  }

  // --- Header & Search Bar View ---
  // --- Header & Search Bar View ---
  Widget _buildSearchBar(AppLocalizations loc) {
    final hasGenreFilter = _filters.count > 0;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          if (!_showAdvancedResults)
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 300),
              child: TextField(
                controller: _searchController,
                style: TextStyle(color: AppTokens.text),
                decoration: InputDecoration(
                  filled: true,
                  fillColor: AppTokens.layer,
                  hintText: loc.genresSearchPlaceholder,
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                ),
              ),
            ),
          if (!_showAdvancedResults)
            _fluentFilterChip(
            label: _isAscending ? loc.genresSortAlphabeticalAsc : loc.genresSortAlphabeticalDesc,
            selected: !_isAscending,
            icon: Icons.sort_by_alpha_rounded,
            onSelected: (val) {
              _toggleSort();
            },
          ),
          _fluentFilterChip(
            label: hasGenreFilter
                ? '${loc.genresFilters} (${_filters.count})'
                : loc.genresFiltersButton,
            selected: _showAdvancedResults || hasGenreFilter,
            icon: Icons.tune_rounded,
            onSelected: (val) {
              _showFilterSheet();
            },
          ),
          if (hasGenreFilter) ...[
            _fluentFilterChip(
              label: loc.stgClear,
              selected: false,
              icon: Icons.close_rounded,
              onSelected: (val) {
                setState(() {
                  _filters = const CatalogFilters();
                  _results.clear();
                  _firstSearchDone = false;
                });
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _fluentFilterChip({
    required String label,
    required bool selected,
    required IconData icon,
    required ValueChanged<bool> onSelected,
  }) {
    return FilterChip(
      showCheckmark: false,
      avatar: Icon(
        icon,
        size: 16,
        color: selected ? AppTokens.onAccent : AppTokens.textSub,
      ),
      label: Text(
        label,
        style: TextStyle(
          color: selected ? AppTokens.onAccent : AppTokens.text,
          fontWeight: FontWeight.bold,
          fontSize: 13,
        ),
      ),
      selected: selected,
      selectedColor: AppTokens.accent,
      backgroundColor: AppTokens.layer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(
          color: selected ? AppTokens.accent : Colors.white.withValues(alpha: 0.08),
        ),
      ),
      onSelected: onSelected,
    );
  }

  // --- Genres Grid View ---
  Widget _buildGenresGrid(AppLocalizations loc) {
    if (_filteredGenres.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search_off_rounded, size: 64, color: AppTokens.textSub.withValues(alpha: 0.5)),
            const SizedBox(height: 16),
            Text(
              loc.genresNoResults,
              style: TextStyle(color: AppTokens.textSub, fontSize: 16),
            ),
          ],
        ),
      );
    }

    return GridView.builder(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 8,
        bottom: MediaQuery.of(context).padding.bottom + 20,
      ),
      gridDelegate: genreGrid(context),
      itemCount: _filteredGenres.length,
      itemBuilder: (context, index) {
        final genre = _filteredGenres[index];
        return GenreTile(
          genre: genre,
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (context) => GenreAnimeListPage(genre: genre),
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildSkeletonGrid() {
    return KumaShimmer(
      child: GridView.builder(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        gridDelegate: genreGrid(context),
        itemCount: 16,
        itemBuilder: (context, index) => Container(
          decoration: BoxDecoration(
            color: AppTokens.layer,
            borderRadius: BorderRadius.circular(16),
          ),
        ),
      ),
    );
  }

  // --- Advanced Results View ---
  Widget _buildAdvancedResults(AppLocalizations loc) {
    if (_failed && _results.isEmpty) {
      return Center(child: FilledButton(onPressed: () => getAdvancedList(), child: Text(loc.retry)));
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: _results.isEmpty && !_searchingAdvanced
          ? Center(
              child: _firstSearchDone
                  ? Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Image(
                          image: KumaAssetImage('lib/assets/images/ghost.png'),
                          color: AppTokens.text,
                          height: 80,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          loc.genresNoMatches,
                          style: TextStyle(color: AppTokens.text, fontSize: 17),
                        ),
                      ],
                    )
                  : Text(
                      loc.genresApplyFiltersHint,
                      style: TextStyle(color: AppTokens.text, fontSize: 16),
                      textAlign: TextAlign.center,
                    ),
            )
          : CustomScrollView(
              controller: _advancedScrollController,
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.all(16),
                  sliver: SliverGrid.builder(
                    gridDelegate: CatalogGrid(context, metadata: false),
                    itemCount: _results.length,
                    itemBuilder: (context, index) {
                      final anime = _results[index];
                      final title = anime.title['english'] ?? anime.title['romaji'] ?? '';
                      return Cards.animeCard(
                        anime.id,
                        (currentUserSettings?.nativeTitle ?? false) ? anime.title['native'] ?? title : title,
                        anime.cover,
                        rating: anime.rating,
                        ongoing: anime.status == 'RELEASING',
                      );
                    },
                  ),
                ),
                if (_searchingAdvanced)
                  SliverToBoxAdapter(child: Center(child: AppLoading(color: AppTokens.accent, size: 40))),
                SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 24)),
              ],
            ),
    );
  }

  void _showFilterSheet() {
    _filters.edit(context, (sort) => _toFriendlyString(sort.value)).then((filters) {
      if (!mounted || filters == null) return;
      setState(() {
        _filters = filters;
        _results.clear();
        _firstSearchDone = false;
        _searchingAdvanced = false;
        _isAdvancedLazyLoading = false;
      });
      if (_showAdvancedResults) getAdvancedList();
    });
  }
}
