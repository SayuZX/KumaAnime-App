import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/anime/downloader/downloadManager.dart';
import 'package:kumaanime/core/app/runtimeDatas.dart';
import 'package:kumaanime/core/data/bookmarks.dart';
import 'package:kumaanime/core/data/downloadHistory.dart';
import 'package:kumaanime/core/data/watch_history.dart';
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/android/pages/library/libraryData.dart';
import 'package:kumaanime/ui/models/widgets/cards/historyPoster.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/models/widgets/cards.dart';
import 'package:kumaanime/ui/models/widgets/cards/resumeBanner.dart';
import 'package:kumaanime/ui/models/widgets/miniResumePlayer.dart';
import 'package:kumaanime/ui/pages/downloads.dart';
import 'package:kumaanime/ui/pages/history.dart';
import 'package:kumaanime/ui/pages/search.dart';

class LibraryPage extends StatefulWidget {
  final bool isTab;
  const LibraryPage({super.key, this.isTab = false});

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  final _history = ValueNotifier<List<WatchHistoryEntry>?>(null);
  final _planning = ValueNotifier<List<UserAnimeListItem>?>(null);
  int _historyGeneration = 0;
  int _planningGeneration = 0;
  bool _historyError = false;
  bool _planningError = false;
  List<WatchHistoryEntry> _inProgress = const [];
  List<WatchHistoryEntry> _top = const [];

  @override
  void initState() {
    super.initState();
    WatchHistory.instance.revision.addListener(_loadHistory);
    watchlistRevision.addListener(_loadPlanning);
    _refresh();
  }

  @override
  void dispose() {
    WatchHistory.instance.revision.removeListener(_loadHistory);
    watchlistRevision.removeListener(_loadPlanning);
    _history.dispose();
    _planning.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await Future.wait([_loadHistory(), _loadPlanning()]);
  }

  Future<void> _loadHistory() async {
    if (!mounted) return;
    final generation = ++_historyGeneration;
    try {
      final all = await WatchHistory.instance.recent();
      if (!mounted || generation != _historyGeneration) return;
      if (!_historyError && identical(all, _history.value)) return;
      _inProgress = all
          .where((item) => item.inProgress)
          .toList(growable: false);
      _top = List.of(all)..sort((a, b) => b.watched.compareTo(a.watched));
      if (_top.length > 10) _top.length = 10;
      _historyError = false;
      _history.value = all;
    } catch (_) {
      if (!mounted || generation != _historyGeneration) return;
      _historyError = true;
      if (_history.value?.isNotEmpty != true) _history.value = [];
    }
  }

  Future<void> _loadPlanning() async {
    if (!mounted) return;
    final generation = ++_planningGeneration;
    final name = storedUserData?.name;
    try {
      final items = await loadWatchlist(name);
      if (!mounted || generation != _planningGeneration) return;
      _planningError = false;
      _planning.value = items;
    } catch (_) {
      if (!mounted || generation != _planningGeneration) return;
      _planningError = true;
      if (_planning.value?.isNotEmpty != true) _planning.value = [];
    }
  }

  Future<void> _discover() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const Search()));
    if (mounted) await _refresh();
  }

  void _downloads() {
    Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const DownloadsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    return Scaffold(
      backgroundColor: palette.background,
      body: SafeArea(
        top: !widget.isTab,
        bottom: false,
        child: RefreshIndicator(
          onRefresh: _refresh,
          color: palette.accent,
          backgroundColor: palette.layer,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.only(
              top: 12,
              bottom:
                  MediaQuery.paddingOf(context).bottom +
                  (widget.isTab ? 96 : 170),
            ),
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          loc.navLibrary,
                          style: palette.typography.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    AppIconButton(
                      icon: AppIcons.search01,
                      tooltip: loc.searchTitle,
                      onPressed: _discover,
                      size: 48,
                    ),
                    const SizedBox(width: AppSpacing.sm),
                    ValueListenableBuilder<int>(
                      valueListenable: DownloadManager.downloadsCount,
                      child: AppIconButton(
                        icon: AppIcons.download01,
                        tooltip: loc.dlTitle,
                        onPressed: _downloads,
                        size: 48,
                        tonal: true,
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
              ResumeBanner(
                onResume: (session) =>
                    MiniResumePlayer.resume(context, session),
              ),
              ValueListenableBuilder(
                valueListenable: _history,
                builder: (context, history, _) {
                  if (history == null) return const _RailSkeleton();
                  if (_historyError && history.isEmpty) {
                    return AndroidStateView.offline(
                      compact: true,
                      onAction: _loadHistory,
                    );
                  }
                  if (_inProgress.isEmpty) return const SizedBox.shrink();
                  return _historyRail(loc.libContinueWatching, _inProgress);
                },
              ),
              ValueListenableBuilder(
                valueListenable: _planning,
                builder: (context, planned, _) {
                  if (planned == null) return const _RailSkeleton();
                  if (_planningError && planned.isEmpty) {
                    return AndroidStateView.offline(
                      compact: true,
                      onAction: _loadPlanning,
                    );
                  }
                  if (planned.isEmpty) return const SizedBox.shrink();
                  return _rail(
                    storedUserData == null
                        ? loc.libLocalBookmarks
                        : loc.libWatchlist,
                    planned.length,
                    (index, width) {
                      final item = planned[index];
                      final watched = item.watchProgress ?? 0;
                      final total = item.episodes ?? 0;
                      return SizedBox(
                        width: width,
                        child: Cards.animeCard(
                          item.id,
                          pickTitle(item.title),
                          item.coverImage,
                          rating: item.rating,
                          afterNavigation: _loadPlanning,
                          subText: watched > 0
                              ? total <= 0
                                    ? '${loc.episode} $watched'
                                    : loc.homeEpisodeOf(watched, total)
                              : total > 0
                              ? loc.sidEpisodesCount('$total')
                              : null,
                        ),
                      );
                    },
                  );
                },
              ),
              ValueListenableBuilder(
                valueListenable: _history,
                builder: (context, history, _) {
                  if (history == null || history.isEmpty)
                    return const SizedBox.shrink();
                  return Column(
                    children: [
                      _historyRail(
                        loc.libHistory,
                        history,
                        onViewAll: () => Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => Scaffold(
                              appBar: FluentAppBar(title: loc.libHistory),
                              body: const HistoryPage(isTab: true),
                            ),
                          ),
                        ),
                      ),
                      _historyRail(loc.libMostWatched, _top),
                    ],
                  );
                },
              ),
              ValueListenableBuilder(
                valueListenable: DownloadHistory.listenable,
                builder: (context, _, __) {
                  final items = completedLibraryDownloads();
                  if (items.isEmpty) return const SizedBox.shrink();
                  return Padding(
                    padding: EdgeInsets.symmetric(horizontal: gutter),
                    child: Column(
                      children: [
                        FluentSectionHeader(
                          title: loc.libDownloads,
                          padding: const EdgeInsets.symmetric(
                            vertical: AppSpacing.sm,
                          ),
                          actionLabel: loc.libManage,
                          onAction: _downloads,
                        ),
                        for (final item in items.take(4))
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppSpacing.md,
                            ),
                            child: DownloadEntry(item: item, android: false),
                          ),
                      ],
                    ),
                  );
                },
              ),
              ListenableBuilder(
                listenable: Listenable.merge([_planning, _history]),
                builder: (context, _) {
                  if (_history.value?.isEmpty != true ||
                      _planning.value?.isEmpty != true ||
                      _historyError ||
                      _planningError)
                    return const SizedBox.shrink();
                  return AndroidStateView.empty(
                    compact: true,
                    title: loc.homeSearchHint,
                    body: loc.libEmpty,
                    actionLabel: loc.searchTitle,
                    onAction: _discover,
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _historyRail(
    String title,
    List<WatchHistoryEntry> entries, {
    VoidCallback? onViewAll,
  }) => _rail(
    title,
    entries.length,
    (index, width) => HistoryPoster(item: entries[index], width: width),
    onViewAll: onViewAll,
  );

  Widget _rail(
    String title,
    int count,
    Widget Function(int, double) buildItem, {
    VoidCallback? onViewAll,
  }) {
    final screen = MediaQuery.sizeOf(context).width;
    final compact = screen < 700;
    final width = (compact ? 132 : 164) * catalogScale;
    return AppRail(
      key: PageStorageKey(title),
      title: title,
      actionLabel: onViewAll == null
          ? null
          : AppLocalizations.of(context).homeViewAll,
      onAction: onViewAll,
      gutter: AppSpacing.gutter(screen),
      height: width * 1.5 + posterCaptionHeight(context),
      itemCount: count,
      itemBuilder: (context, index) =>
          AppEntrance(index: index, child: buildItem(index, width)),
    );
  }
}

class _RailSkeleton extends StatelessWidget {
  const _RailSkeleton();

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).width;
    final gutter = AppSpacing.gutter(screen);
    final width = (screen < 700 ? 132 : 164) * catalogScale;
    return KumaShimmer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ShimmerBox(
            width: 168,
            height: 20,
            radius: AppRadius.sm,
            margin: EdgeInsets.symmetric(
              horizontal: gutter,
              vertical: AppSpacing.md,
            ),
          ),
          SizedBox(
            height: width * 1.5 + posterCaptionHeight(context),
            child: ListView.separated(
              padding: EdgeInsets.symmetric(horizontal: gutter),
              scrollDirection: Axis.horizontal,
              itemCount: 8,
              separatorBuilder: (_, __) => const SizedBox(width: AppSpacing.md),
              itemBuilder: (_, __) =>
                  SizedBox(width: width, child: const CatalogPosterSkeleton()),
            ),
          ),
        ],
      ),
    );
  }
}
