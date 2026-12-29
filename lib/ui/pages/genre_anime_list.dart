import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/ui/models/widgets/backButton.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/skeletons.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';

class GenreAnimeListPage extends StatefulWidget {
  final String genre;

  const GenreAnimeListPage({
    super.key,
    required this.genre,
  });

  @override
  State<GenreAnimeListPage> createState() => _GenreAnimeListPageState();
}

class _GenreAnimeListPageState extends State<GenreAnimeListPage> {
  final ScrollController _scrollController = ScrollController();
  final List<dynamic> _animeList = [];
  bool _isLoading = true;
  bool _isLazyLoading = false;
  bool _hasError = false;
  int _currentPage = 1;
  bool _hasMore = true;

  AnilistSortType _selectedSort = AnilistSortType.trendingDesc;

  @override
  void initState() {
    super.initState();
    _fetchAnime();
    _scrollController.addListener(_scrollListener);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollListener() {
    if (_scrollController.position.pixels >=
        _scrollController.position.maxScrollExtent - 300) {
      if (!_isLazyLoading && _hasMore && !_isLoading) {
        _fetchAnime(loadMore: true);
      }
    }
  }

  Future<void> _fetchAnime({bool loadMore = false, bool reset = false}) async {
    if (reset) {
      setState(() {
        _currentPage = 1;
        _animeList.clear();
        _isLoading = true;
        _hasError = false;
        _hasMore = true;
      });
    } else if (loadMore) {
      setState(() {
        _isLazyLoading = true;
        _hasError = false;
      });
    } else {
      setState(() {
        _isLoading = true;
        _hasError = false;
      });
    }

    try {
      final res = await AnilistQueries().advancedSearch(
        genres: [widget.genre],
        page: _currentPage,
        sort: _selectedSort,
      );

      if (!mounted) return;

      setState(() {
        if (res.isEmpty) {
          _hasMore = false;
        } else {
          _animeList.addAll(res);
          _currentPage++;
        }
        _isLoading = false;
        _isLazyLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
        _isLoading = false;
        _isLazyLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final isDesktop = Platform.isWindows || Platform.isLinux;

    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        child: Padding(
          padding: pagePadding(context),
          child: Column(
            children: [
              _buildHeader(loc),
              Expanded(
                child: _buildBody(loc, isDesktop),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(AppLocalizations loc) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        children: [
          KumaBackButton(),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              loc.genreAnimeListTitle(widget.genre),
              style: AppTypography.title,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          _buildSortMenu(loc),
        ],
      ),
    );
  }

  Widget _buildSortMenu(AppLocalizations loc) {
    return PopupMenuButton<AnilistSortType>(
      icon: Icon(Icons.sort_rounded, color: AppTokens.text),
      color: AppTokens.sheet,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      onSelected: (sort) {
        if (_selectedSort != sort) {
          _selectedSort = sort;
          _fetchAnime(reset: true);
        }
      },
      itemBuilder: (context) => [
        PopupMenuItem(
          value: AnilistSortType.trendingDesc,
          child: Text(
            loc.sortTrending,
            style: TextStyle(
              color: _selectedSort == AnilistSortType.trendingDesc
                  ? AppTokens.accent
                  : AppTokens.text,
            ),
          ),
        ),
        PopupMenuItem(
          value: AnilistSortType.popularityDesc,
          child: Text(
            loc.sortPopularity,
            style: TextStyle(
              color: _selectedSort == AnilistSortType.popularityDesc
                  ? AppTokens.accent
                  : AppTokens.text,
            ),
          ),
        ),
        PopupMenuItem(
          value: AnilistSortType.scoreDesc,
          child: Text(
            loc.sortScore,
            style: TextStyle(
              color: _selectedSort == AnilistSortType.scoreDesc
                  ? AppTokens.accent
                  : AppTokens.text,
            ),
          ),
        ),
        PopupMenuItem(
          value: AnilistSortType.startDateDesc,
          child: Text(
            loc.sortNewest,
            style: TextStyle(
              color: _selectedSort == AnilistSortType.startDateDesc
                  ? AppTokens.accent
                  : AppTokens.text,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildBody(AppLocalizations loc, bool isDesktop) {
    if (_isLoading) {
      return const AnimeGridSkeleton(padding: EdgeInsets.only(top: 12));
    }

    if (_hasError) {
      return _buildErrorState(loc);
    }

    if (_animeList.isEmpty) {
      return _buildEmptyState(loc);
    }

    return CustomScrollView(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: EdgeInsets.only(
              top: 12, bottom: MediaQuery.paddingOf(context).bottom + 20),
          sliver: SliverGrid.builder(
            gridDelegate: CatalogGrid(context, metadata: false),
            itemCount: _animeList.length,
            itemBuilder: (context, index) {
              final item = _animeList[index];
              final defaultTitle =
                  item.title['english'] ?? item.title['romaji'] ?? '';
              final title = (currentUserSettings?.nativeTitle ?? false)
                  ? item.title['native'] ?? defaultTitle
                  : defaultTitle;

              return Center(
                child: Cards.animeCard(
                  item.id,
                  title,
                  item.cover,
                  ongoing: item.status == "RELEASING",
                  rating: item.rating,
                  isMobile: !isDesktop,
                ),
              );
            },
          ),
        ),
        if (_isLazyLoading)
          const SliverToBoxAdapter(
              child: Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Center(child: AppLoading(size: 36)),
          )),
      ],
    );
  }

  Widget _buildEmptyState(AppLocalizations loc) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.movie_filter_rounded,
            color: AppTokens.textSub.withValues(alpha: 0.5),
            size: 64,
          ),
          const SizedBox(height: 16),
          Text(
            loc.genreAnimeNoResults,
            style: TextStyle(
              color: AppTokens.textSub,
              fontSize: 16,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState(AppLocalizations loc) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: AppTokens.accent,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text(
              loc.genresErrorLoading,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppTokens.textSub,
                fontSize: 16,
              ),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => _fetchAnime(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTokens.accent,
                foregroundColor: AppTokens.onAccent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              ),
              child: Text(loc.genresRetry),
            ),
          ],
        ),
      ),
    );
  }
}
