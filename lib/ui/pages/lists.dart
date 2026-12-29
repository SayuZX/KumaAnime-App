import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/commons/enums.dart';
import 'package:kumaanime/core/database/anilist/queries.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/ui/pages/search.dart';

const _categories = [MediaStatus.CURRENT, MediaStatus.PLANNING, MediaStatus.DROPPED, MediaStatus.COMPLETED];

class AnimeLists extends StatefulWidget {
  const AnimeLists({super.key});

  @override
  State<AnimeLists> createState() => _AnimeListsState();
}

class _AnimeListsState extends State<AnimeLists> {
  final _query = ValueNotifier<String>('');
  final _sort = ValueNotifier(SortType.RecentlyUpdated);
  Map<String, List<UserAnimeListItem>>? _data;
  bool _error = false;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    _sort.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    if (_error) setState(() => _error = false);
    try {
      final name = storedUserData?.name;
      final lists = name == null ? const <UserAnimeList>[] : await AnilistQueries().getUserAnimeList(name);
      if (!mounted || generation != _generation) return;
      setState(() => _data = {for (final list in lists) list.status: list.list});
    } catch (error) {
      Logs.app.log('Anime lists: $error');
      if (mounted && generation == _generation) setState(() => _error = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final data = _data;
    int count(MediaStatus status) => data?[status.name]?.length ?? 0;
    return Scaffold(
      backgroundColor: palette.background,
      appBar: FluentAppBar(
        title: loc.listsUserList(storedUserData?.name ?? ''),
        actions: [
          if (data != null)
            AppIconButton(icon: AppIcons.refresh, tooltip: MaterialLocalizations.of(context).refreshIndicatorSemanticLabel,
              onPressed: _load, size: 48),
        ],
      ),
      body: SafeArea(
        top: false,
        child: data == null
            ? _error
                ? AndroidStateView.offline(onAction: _load, scrollable: true)
                : const KumaShimmer(child: CustomScrollView(slivers: [CatalogSliverSkeleton()]))
            : DefaultTabController(
                length: _categories.length,
                animationDuration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : AppAnimations.normal,
                child: Column(children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 12),
                    child: Row(children: [
                      Expanded(child: AppSearchField(
                        hint: loc.searchHint,
                        margin: EdgeInsets.zero,
                        debounce: const Duration(milliseconds: 120),
                        onChanged: (value) => _query.value = value.trim().toLowerCase(),
                      )),
                      const SizedBox(width: AppSpacing.sm),
                      ValueListenableBuilder<SortType>(
                        valueListenable: _sort,
                        builder: (context, sort, _) => PopupMenuButton<SortType>(
                          initialValue: sort,
                          onSelected: (value) => _sort.value = value,
                          color: palette.sheet,
                          tooltip: loc.listsSortTooltip,
                          icon: AppIcon(AppIcons.sortByDown01, color: palette.accent, size: AppIconSize.lg),
                          itemBuilder: (context) => [
                            for (final value in SortType.values)
                              CheckedPopupMenuItem(
                                value: value,
                                checked: sort == value,
                                child: Text(switch (value) {
                                  SortType.AtoZ => loc.listsSortAtoZ,
                                  SortType.RecentlyUpdated => loc.listsSortRecent,
                                  SortType.TopRated => loc.listsSortTopRated,
                                }, style: palette.typography.body),
                              ),
                          ],
                        ),
                      ),
                    ]),
                  ),
                  TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    dividerColor: palette.stroke,
                    labelColor: palette.accent,
                    unselectedLabelColor: palette.textSub,
                    labelStyle: palette.typography.bodyStrong,
                    padding: EdgeInsets.symmetric(horizontal: gutter - AppSpacing.md),
                    labelPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
                    indicatorColor: palette.accent,
                    tabs: [
                      Tab(text: loc.listsWatching(count(MediaStatus.CURRENT))),
                      Tab(text: loc.listsPlanning(count(MediaStatus.PLANNING))),
                      Tab(text: loc.listsDropped(count(MediaStatus.DROPPED))),
                      Tab(text: loc.listsCompleted(count(MediaStatus.COMPLETED))),
                    ],
                  ),
                  Expanded(child: TabBarView(children: [
                    for (final status in _categories)
                      _CollectionGrid(
                        key: PageStorageKey(status),
                        items: data[status.name] ?? const [],
                        query: _query,
                        sort: _sort,
                        refresh: _load,
                      ),
                  ])),
                ]),
              ),
      ),
    );
  }
}

class _CollectionGrid extends StatelessWidget {
  const _CollectionGrid({super.key, required this.items, required this.query, required this.sort, required this.refresh});
  final List<UserAnimeListItem> items;
  final ValueNotifier<String> query;
  final ValueNotifier<SortType> sort;
  final Future<void> Function() refresh;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    if (items.isEmpty) {
      return RefreshIndicator(
        onRefresh: refresh,
        child: AndroidStateView.empty(
          title: loc.stateEmpty, body: loc.homeSearchHint, scrollable: true, compact: true,
          actionLabel: loc.searchTitle,
          onAction: () async {
            await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const Search()));
            await refresh();
          },
        ),
      );
    }
    return ValueListenableBuilder<SortType>(
      valueListenable: sort,
      builder: (context, order, _) {
        final ordered = switch (order) {
          SortType.RecentlyUpdated => items,
          SortType.AtoZ => (List.of(items)..sort((a, b) => pickTitle(a.title).compareTo(pickTitle(b.title)))),
          SortType.TopRated => (List.of(items)..sort((a, b) => (b.rating ?? 0).compareTo(a.rating ?? 0))),
        };
        return ValueListenableBuilder<String>(
          valueListenable: query,
          builder: (context, filter, _) {
            final visible = filter.isEmpty ? ordered : ordered.where((item) =>
                item.title.values.any((t) => t?.toLowerCase().contains(filter) == true)).toList();
            return RefreshIndicator(
              onRefresh: refresh,
              child: AppSwap(child: visible.isEmpty
                ? const AndroidStateView(key: ValueKey('empty'), kind: AndroidStateKind.noResults,
                    compact: true, scrollable: true)
                : GridView.builder(
                    key: ValueKey(order),
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: EdgeInsets.fromLTRB(gutter, 16, gutter, 24),
                    gridDelegate: CatalogGrid(context, compact: currentUserSettings?.listLayout == 'compact'),
                    itemCount: visible.length,
                    itemBuilder: (context, index) {
                      final item = visible[order == SortType.RecentlyUpdated ? visible.length - 1 - index : index];
                      final watched = item.watchProgress ?? 0;
                      final total = item.episodes ?? 0;
                      return Cards.animeCard(
                        item.id, pickTitle(item.title), item.coverImage,
                        rating: item.rating, afterNavigation: refresh,
                        subText: watched > 0
                            ? total > 0 ? loc.homeEpisodeOf(watched, total) : '${loc.episode} $watched'
                            : total > 0 ? loc.sidEpisodesCount('$total') : null,
                      );
                    },
                  )),
            );
          },
        );
      },
    );
  }
}
