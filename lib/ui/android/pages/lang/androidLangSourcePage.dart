import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/android/pages/lang/androidLangCard.dart';
import 'package:kumaanime/ui/android/pages/lang/androidLangDetailPage.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';
import 'package:kumaanime/ui/models/providers/subIndoCatalog.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogFeed.dart';
import 'package:kumaanime/ui/models/widgets/cards/subIndoSpotlight.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/offlineState.dart';

class AndroidLangSourcePage extends StatefulWidget {
  final AnimeLangSource source;
  final String title;
  final String searchHint;

  const AndroidLangSourcePage({
    super.key,
    required this.source,
    required this.title,
    required this.searchHint,
  });

  factory AndroidLangSourcePage.indo(AppLocalizations loc) =>
      AndroidLangSourcePage(
        source: OtakuDesu(),
        title: loc.subIndo,
        searchHint: loc.subIndoSearchHint,
      );

  @override
  State<AndroidLangSourcePage> createState() => _AndroidLangSourcePageState();
}

class _AndroidLangSourcePageState extends State<AndroidLangSourcePage> {
  late final _catalog = SubIndoCatalog(widget.source, isOnline: NetworkCheck.isOnline);
  final _scroll = ScrollController();
  final _searchController = TextEditingController();
  final _searchFocus = FocusNode();
  bool _searchOpen = false;
  bool _openingGenres = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _initialLoad();
  }

  Future<void> _initialLoad() async {
    final result = await _catalog.reload(fromCache: true);
    if (!mounted || result == CatalogLoad.superseded) return;
    _catalog.genres.load().ignore();
  }

  @override
  void dispose() {
    _catalog.pages.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients || _scroll.position.extentAfter > 320) return;
    final pages = _catalog.pages;
    if (pages.hasNextPage && !pages.loadingMore.value) pages.loadMore();
  }

  void _closeSearch() {
    _searchFocus.unfocus();
    _searchController.clear();
    _catalog.pages.clearSearch();
    setState(() => _searchOpen = false);
  }

  void _toggleSearch() {
    if (_searchOpen) return _closeSearch();
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searchOpen) _searchFocus.requestFocus();
    });
  }

  void _selectMode(SubIndoMode mode, {SubIndoGenre? genre}) {
    if (mode == _catalog.mode && mode != SubIndoMode.genre) return;
    _searchController.clear();
    setState(() => _searchOpen = false);
    _catalog.select(mode, genre: genre);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _showGenres() async {
    if (_openingGenres) return;
    final loc = AppLocalizations.of(context);
    final List<SubIndoGenre> genres;
    _openingGenres = true;
    try {
      genres = await _catalog.genres.load();
    } catch (_) {
      if (mounted) AppNotification.error(loc.subIndoLoadError);
      return;
    } finally {
      _openingGenres = false;
    }
    if (!mounted) return;
    await AppBottomSheet.show<void>(
      context,
      title: loc.langGenres,
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final genre in genres)
            FluentChip(
              label: genre.title,
              selected: _catalog.genre?.genreId == genre.genreId,
              onTap: () {
                Navigator.pop(context);
                _selectMode(SubIndoMode.genre, genre: genre);
              },
            ),
        ],
      ),
    );
  }

  Future<void> _refresh() async {
    if (_catalog.pages.query case final query?) return _search(query);
    await _catalog.reload();
  }

  Future<void> _search(String query) {
    final search = _catalog.pages.search(query);
    if (query.trim().isEmpty) {
      _searchController.clear();
    } else if (_scroll.hasClients && _scroll.offset > 0) {
      _scroll.jumpTo(0);
    }
    return search;
  }

  void _open(SubIndoAnime anime) {
    AndroidRoutes.push(
      context,
      AndroidLangDetailPage(animeId: anime.animeId, source: _catalog.source),
    );
  }

  double get _gutter => AppSpacing.gutter(MediaQuery.sizeOf(context).width);

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final barHeight = (scaler.scale(15) * 1.4 + 36).clamp(60.0, double.infinity);
    final tabsHeight = (scaler.scale(13) * 1.3 + 24).clamp(56.0, double.infinity);
    return Scaffold(
      backgroundColor: palette.background,
      appBar: AppBar(
        backgroundColor: palette.background,
        foregroundColor: palette.text,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: barHeight,
        titleSpacing: 0,
        title: _searchOpen
            ? AppSearchField(
                controller: _searchController,
                focusNode: _searchFocus,
                autofocus: true,
                hint: widget.searchHint,
                margin: EdgeInsets.zero,
                onChanged: (query) {
                  if (_searchOpen && query.trim() != _catalog.pages.query) {
                    _search(query);
                  }
                },
                onSubmitted: _search,
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.title, style: palette.typography.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                  if (scaler.scale(15) <= 18)
                    Text(_catalog.source is OtakuDesu ? loc.subIndoTagline : widget.searchHint,
                        style: palette.typography.caption, maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
        actions: [
          IconButton(
            tooltip: _searchOpen ? loc.langCancel : widget.searchHint,
            onPressed: _toggleSearch,
            icon: AppSwap(child: AppIcon(
              _searchOpen ? AppIcons.cancel01 : AppIcons.search01,
              key: ValueKey(_searchOpen), size: AppIconSize.md, color: palette.text,
            )),
          ),
          const SizedBox(width: AppSpacing.xs),
        ],
        bottom: _searchOpen ? null : PreferredSize(
          preferredSize: Size.fromHeight(tabsHeight),
          child: SizedBox(
            height: tabsHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(_gutter, 0, _gutter, AppSpacing.sm),
              itemCount: SubIndoMode.values.length,
              separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.sm),
              itemBuilder: (context, index) {
                final mode = SubIndoMode.values[index];
                return FluentChip(
                  label: _modeLabel(loc, mode),
                  selected: mode == _catalog.mode,
                  icon: switch (mode) {
                    SubIndoMode.ongoing => AppIcons.playCircle,
                    SubIndoMode.completed => AppIcons.checkmarkCircle02,
                    SubIndoMode.genre => AppIcons.grid,
                  },
                  onTap: mode == SubIndoMode.genre ? _showGenres : () => _selectMode(mode),
                );
              },
            ),
          ),
        ),
      ),
      body: CatalogFeed<SubIndoAnime>(
        pages: _catalog.pages,
        scroll: _scroll,
        onRefresh: _refresh,
        onCancel: _closeSearch,
        emptyMessage: loc.subIndoEmpty,
        errorMessage: (_) => loc.subIndoLoadError,
        hasSpotlight: _catalog.mode != SubIndoMode.genre,
        content: (items, query) => _bodySlivers(loc, items, query),
      ),
    );
  }

  String _modeLabel(AppLocalizations loc, SubIndoMode mode) => switch (mode) {
    SubIndoMode.ongoing => loc.langOngoing,
    SubIndoMode.completed => loc.langCompleted,
    SubIndoMode.genre => _catalog.genre?.title ?? loc.langGenres,
  };

  List<Widget> _bodySlivers(
    AppLocalizations loc,
    List<SubIndoAnime> items,
    String? query,
  ) {
    final showSpotlight = query == null && items.length >= 3 &&
        _catalog.mode != SubIndoMode.genre;
    final count = items.length >= 6 ? 5 : 2;
    final title = _modeLabel(loc, _catalog.mode);
    return [
      if (showSpotlight)
        SliverToBoxAdapter(
          child: SubIndoSpotlight(
            items: items,
            count: count,
            eyebrow: '${loc.subIndoPopular}  /  $title',
            onOpen: _open,
          ),
        ),
      SliverToBoxAdapter(
        child: query == null
            ? FluentSectionHeader(
                title: title,
                padding: EdgeInsets.fromLTRB(
                  _gutter,
                  showSpotlight ? AppSpacing.lg : AppSpacing.sm,
                  _gutter,
                  AppSpacing.md,
                ),
              )
            : FluentSectionHeader(
                title: '"$query"',
                actionLabel: loc.langCancel,
                onAction: _closeSearch,
                padding: EdgeInsets.fromLTRB(_gutter, 4, _gutter, 8),
              ),
      ),
      CatalogCardGrid<SubIndoAnime>(
        items: items,
        offset: showSpotlight ? count : 0,
        card: (anime) => AndroidLangCard(anime: anime, onTap: () => _open(anime)),
      ),
    ];
  }
}
