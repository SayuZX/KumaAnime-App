import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/anime/downloader/types.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/bookmarks.dart';
import 'package:kumaanime/core/data/downloadHistory.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/social/socialService.dart';
import 'package:kumaanime/features/content/browse/destinations.dart';
import 'package:kumaanime/features/nchat/profile/profile.dart'
    show ProfileRepository, ProfileWishlist;
import 'package:kumaanime/ui/models/widgets/cards/historyPoster.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/android/pages/library/androidDownloadsPage.dart';
import 'package:kumaanime/ui/android/pages/library/libraryData.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/cards/resumeBanner.dart';
import 'package:kumaanime/ui/pages/downloads.dart';
import 'package:kumaanime/ui/pages/history.dart';
import 'package:kumaanime/ui/pages/search.dart';

class AndroidLibraryPage extends StatefulWidget {
  const AndroidLibraryPage({super.key});

  @override
  State<AndroidLibraryPage> createState() => _AndroidLibraryPageState();
}

class _AndroidLibraryPageState extends State<AndroidLibraryPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _social = SocialService.instance;
  late String? _owner = _social.memberUid;

  @override
  void initState() {
    super.initState();
    _social.profileNotifier.addListener(_accountChanged);
  }

  void _accountChanged() {
    final owner = _social.memberUid;
    if (_owner != owner) setState(() => _owner = owner);
  }

  @override
  void dispose() {
    _social.profileNotifier.removeListener(_accountChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final owner = _owner;
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return SafeArea(
      bottom: false,
      child: DefaultTabController(
        length: owner == null ? 4 : 5,
        animationDuration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : AppAnimations.normal,
        child: Column(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(gutter, 8, gutter, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        loc.navLibrary,
                        style: palette.typography.display,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  AppIconButton(
                    icon: AppIcons.search01,
                    tooltip: loc.searchTitle,
                    size: 48,
                    onPressed: () =>
                        AndroidRoutes.push(context, const Search.android()),
                  ),
                  const SizedBox(width: AppSpacing.sm),
                  ValueListenableBuilder<int>(
                    valueListenable: DownloadManager.downloadsCount,
                    child: AppIconButton(
                      icon: AppIcons.download01,
                      tooltip: loc.dlTitle,
                      size: 48,
                      tonal: true,
                      onPressed: () => AndroidRoutes.push(
                        context,
                        const AndroidDownloadsPage(),
                      ),
                    ),
                    builder: (context, count, child) => Badge.count(
                      count: count,
                      isLabelVisible: count > 0,
                      backgroundColor: palette.accent,
                      textColor: palette.onAccent,
                      child: child,
                    ),
                  ),
                ],
              ),
            ),
            const CatalogDestinations.library(),
            TabBar(
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              dividerColor: Colors.transparent,
              labelColor: palette.accent,
              unselectedLabelColor: palette.textSub,
              labelStyle: palette.typography.bodyStrong,
              labelPadding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
              ),
              padding: EdgeInsets.symmetric(horizontal: gutter),
              indicatorSize: TabBarIndicatorSize.tab,
              indicator: BoxDecoration(
                color: palette.accentSoft,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              tabs: [
                Tab(text: loc.libContinue),
                Tab(text: loc.libWatchlist),
                Tab(text: loc.libHistory),
                Tab(text: loc.dlTitle),
                if (owner != null) Tab(text: loc.profileWishlist),
              ],
            ),
            const SizedBox(height: AppSpacing.md),
            Expanded(
              child: TabBarView(
                children: [
                  const _PosterTab(watchlist: false),
                  const _PosterTab(watchlist: true),
                  const HistoryPage.android(),
                  const _DownloadsTab(),
                  if (owner != null)
                    CustomScrollView(
                      key: PageStorageKey(('wishlist', owner)),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverPadding(
                          padding: EdgeInsets.fromLTRB(
                            gutter,
                            0,
                            gutter,
                            MediaQuery.paddingOf(context).bottom +
                                AppSpacing.xl,
                          ),
                          sliver: ValueListenableBuilder(
                            valueListenable: _social.profileNotifier,
                            builder: (context, _, _) {
                              if (_social.memberUid != owner)
                                return const SliverToBoxAdapter();
                              return ProfileWishlist(
                                repo: ProfileRepository(owner),
                                revision:
                                    _social.accountDocument['socialRevision'],
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PosterTab extends StatefulWidget {
  const _PosterTab({required this.watchlist});
  final bool watchlist;

  @override
  State<_PosterTab> createState() => _PosterTabState();
}

class _PosterTabState extends State<_PosterTab>
    with AutomaticKeepAliveClientMixin {
  List<WatchHistoryEntry>? _history;
  List<UserAnimeListItem>? _watchlist;
  bool _localBookmarks = false;
  int _generation = 0;
  bool _error = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    (widget.watchlist ? watchlistRevision : WatchHistory.instance.revision)
        .addListener(_load);
    _load();
  }

  @override
  void dispose() {
    (widget.watchlist ? watchlistRevision : WatchHistory.instance.revision)
        .removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    if (_error) setState(() => _error = false);
    try {
      if (!widget.watchlist) {
        final entries = await WatchHistory.instance.recent();
        if (!mounted || generation != _generation) return;
        setState(
          () => _history = entries
              .where((entry) => entry.inProgress)
              .toList(growable: false),
        );
        return;
      }
      final name = storedUserData?.name;
      final items = await loadWatchlist(name);
      if (!mounted || generation != _generation) return;
      setState(() {
        _watchlist = items;
        _localBookmarks = name == null;
      });
    } catch (_) {
      if (mounted && generation == _generation) setState(() => _error = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    super.build(context);
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final bottom = MediaQuery.paddingOf(context).bottom + AppSpacing.xl;
    final count = widget.watchlist ? _watchlist?.length : _history?.length;
    final loading = !_error && count == null;
    final empty = count == null || count == 0;
    return RefreshIndicator(
      onRefresh: _load,
      color: palette.accent,
      backgroundColor: palette.layer,
      child: CustomScrollView(
        key: PageStorageKey(widget.watchlist),
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          if (!widget.watchlist)
            SliverToBoxAdapter(
              child: ResumeBanner(
                onResume: (session) =>
                    AndroidRoutes.openWatchFromSession(context, session),
              ),
            ),
          if (_localBookmarks)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
                child: Text(
                  loc.libLocalBookmarks,
                  style: palette.typography.caption,
                ),
              ),
            ),
          if (_error)
            SliverToBoxAdapter(
              child: AndroidStateView.offline(onAction: _load, compact: true),
            )
          else if (empty && !loading)
            SliverToBoxAdapter(
              child: AndroidStateView.empty(
                title: widget.watchlist
                    ? loc.libWatchlist
                    : loc.libContinueWatching,
                body: widget.watchlist
                    ? loc.profileWishlistEmpty
                    : loc.homeSearchHint,
                compact: true,
                actionLabel: loc.searchTitle,
                onAction: () async {
                  await AndroidRoutes.push(context, const Search.android());
                  await _load();
                },
              ),
            ),
          if (loading || !empty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 0),
              sliver: SliverGrid.builder(
                gridDelegate: CatalogGrid(
                  context,
                  compact: currentUserSettings?.listLayout == 'compact',
                ),
                itemCount: count ?? 12,
                itemBuilder: (context, index) {
                  if (count == null) return const CatalogPosterSkeleton();
                  if (!widget.watchlist) {
                    return AppEntrance(
                      index: index,
                      child: HistoryPoster(item: _history![index]),
                    );
                  }
                  final item = _watchlist![index];
                  final total = item.episodes ?? 0;
                  final watched = item.watchProgress ?? 0;
                  return AppEntrance(
                    index: index,
                    child: AndroidPosterCard(
                      id: item.id,
                      title: pickTitle(item.title),
                      cover: item.coverImage,
                      rating: item.rating,
                      watched: watched,
                      total: item.episodes,
                      subText: total > 0
                          ? loc.sidEpisodesCount('$total')
                          : null,
                      afterNavigation: _load,
                    ),
                  );
                },
              ),
            ),
          SliverToBoxAdapter(child: SizedBox(height: bottom)),
        ],
      ),
    );
  }
}

class _DownloadsTab extends StatefulWidget {
  const _DownloadsTab();

  @override
  State<_DownloadsTab> createState() => _DownloadsTabState();
}

class _DownloadsTabState extends State<_DownloadsTab> {
  final _history = DownloadHistory.listenable;
  List<DownloadHistoryItem>? _completed;

  @override
  void initState() {
    super.initState();
    _history.addListener(_invalidate);
  }

  void _invalidate() {
    if (_completed != null) setState(() => _completed = null);
  }

  @override
  void dispose() {
    _history.removeListener(_invalidate);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final bottom = MediaQuery.paddingOf(context).bottom + AppSpacing.xl;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    final items = _completed ??= completedLibraryDownloads();
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: CustomScrollView(
          key: const PageStorageKey('library-downloads'),
          slivers: [
            SliverToBoxAdapter(
              child: FluentSectionHeader(
                title: '${loc.dlCompleted} · ${items.length}',
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 8),
                actionLabel: loc.libManage,
                onAction: () =>
                    AndroidRoutes.push(context, const AndroidDownloadsPage()),
              ),
            ),
            if (items.isEmpty)
              SliverToBoxAdapter(
                child: AndroidStateView.empty(
                  title: loc.dlNoCompleted,
                  compact: true,
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                sliver: SliverList.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, __) =>
                      const SizedBox(height: AppSpacing.md),
                  itemBuilder: (context, index) =>
                      DownloadEntry(item: items[index], android: true),
                ),
              ),
            SliverToBoxAdapter(child: SizedBox(height: bottom)),
          ],
        ),
      ),
    );
  }
}
