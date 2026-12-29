import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/android/kit/androidCards.dart';
import 'package:kumaanime/ui/android/logic/updatesRepository.dart';
import 'package:kumaanime/ui/android/shell/androidNavBar.dart';
import 'package:kumaanime/ui/android/shell/androidRoutes.dart';
import 'package:kumaanime/ui/android/states/androidStateView.dart';
import 'package:kumaanime/ui/pages/info.dart';
import 'package:kumaanime/ui/models/widgets/tabStage.dart';

class AndroidUpdatesPage extends StatefulWidget {
  const AndroidUpdatesPage({super.key});

  @override
  State<AndroidUpdatesPage> createState() => _AndroidUpdatesPageState();
}

class _AndroidUpdatesPageState extends State<AndroidUpdatesPage>
    with AutomaticKeepAliveClientMixin {
  static const List<UpdatesKind> _kinds = [
    UpdatesKind.episodes,
    UpdatesKind.newAnime,
  ];
  UpdatesKind _kind = UpdatesKind.episodes;
  final _visited = <UpdatesKind>{UpdatesKind.episodes};

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final loc = AppLocalizations.of(context);
    final selected = _kinds.contains(_kind) ? _kind : _kinds.first;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.gutter(MediaQuery.sizeOf(context).width),
            MediaQuery.paddingOf(context).top + 10,
            AppSpacing.gutter(MediaQuery.sizeOf(context).width),
            10,
          ),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Text(loc.tabTerbaru, style: context.appColors.typography.display),
          ),
        ),
        FluentSegmented<UpdatesKind>(
          values: _kinds,
          selected: selected,
          iconOf: (k) =>
              k == UpdatesKind.episodes ? AppIcons.listView : AppIcons.tv01,
          labelOf: (k) =>
              k == UpdatesKind.episodes ? loc.updEpisodes : loc.updAnime,
          onChanged: (k) => setState(() {
            _kind = k;
            _visited.add(k);
          }),
        ),
        const SizedBox(height: 12),
        Expanded(
          child: TabStage(
            index: _kinds.indexOf(selected),
            children: [
              for (final kind in _kinds)
                if (_visited.contains(kind))
                  _UpdatesTab(kind: kind, key: ValueKey(kind))
                else
                  const SizedBox.shrink(),
            ],
          ),
        ),
      ],
    );
  }
}

class _UpdatesTab extends StatefulWidget {
  final UpdatesKind kind;
  const _UpdatesTab({super.key, required this.kind});

  @override
  State<_UpdatesTab> createState() => _UpdatesTabState();
}

class _UpdatesTabState extends State<_UpdatesTab>
    with AutomaticKeepAliveClientMixin {
  final _repo = UpdatesRepository();
  final _scroll = ScrollController();
  final List<UpdateItem> _items = [];
  int _page = 1;
  bool _hasNext = true;
  bool _loading = true;
  bool _loadingMore = false;
  bool _error = false;
  bool _offline = false;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _init();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.pixels >= _scroll.position.maxScrollExtent - 320 &&
        !_loadingMore &&
        _hasNext &&
        !_loading) {
      _loadMore();
    }
  }

  Future<void> _init() async {
    final cached = await _repo.cached(widget.kind);
    if (cached != null && cached.isNotEmpty && mounted) {
      setState(() {
        _items.addAll(cached);
        _loading = false;
      });
    }
    await _refresh();
  }

  Future<void> _refresh() async {
    if (!await UpdatesRepository.isOnline()) {
      if (mounted)
        setState(() {
          _offline = _items.isEmpty;
          _loading = false;
        });
      return;
    }
    try {
      final res = await _repo.fetch(widget.kind, 1);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(res.items);
        _page = 1;
        _hasNext = res.hasNextPage;
        _loading = false;
        _error = false;
        _offline = false;
      });
    } catch (_) {
      if (mounted)
        setState(() {
          _error = _items.isEmpty;
          _loading = false;
        });
    }
  }

  Future<void> _loadMore() async {
    setState(() => _loadingMore = true);
    try {
      final res = await _repo.fetch(widget.kind, _page + 1);
      if (!mounted) return;
      setState(() {
        _items.addAll(res.items);
        _page += 1;
        _hasNext = res.hasNextPage;
      });
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  String _relative(AppLocalizations loc, int? ts) {
    if (ts == null) return '';
    final diff = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(ts * 1000),
    );
    if (diff.inDays == 1) return loc.labelAiringTimeYesterday;
    if (diff.inDays > 1) return loc.labelAiringTimeDaysAgo(diff.inDays);
    if (diff.inHours > 0) return loc.labelAiringTimeHoursAgo(diff.inHours);
    if (diff.inMinutes > 0)
      return loc.labelAiringTimeMinutesAgo(diff.inMinutes);
    return loc.labelAiringTimeJustNow;
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    super.build(context);
    final loc = AppLocalizations.of(context);
    final bottom =
        MediaQuery.paddingOf(context).bottom +
        AndroidNavBar.height +
        AppSpacing.xxxl;
    final gutter = AppSpacing.gutter(MediaQuery.sizeOf(context).width);
    if (_loading) {
      return widget.kind == UpdatesKind.episodes
          ? ListView.separated(
              padding: EdgeInsets.fromLTRB(gutter, 4, gutter, 16),
              itemCount: 8,
              separatorBuilder: (_, __) => const SizedBox(height: 12),
              itemBuilder: (_, __) => const ShimmerBox(height: 108),
            )
          : const CustomScrollView(slivers: [CatalogSliverSkeleton()]);
    }
    if (_offline)
      return AndroidStateView.offline(onAction: _refresh, scrollable: true);
    if (_error)
      return AndroidStateView.error(onAction: _refresh, scrollable: true);
    if (_items.isEmpty)
      return AndroidStateView.empty(scrollable: true, onAction: _refresh);

    return RefreshIndicator(
      color: palette.accent,
      backgroundColor: palette.layer,
      onRefresh: _refresh,
      child: CustomScrollView(
        controller: _scroll,
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          if (widget.kind == UpdatesKind.episodes)
            _episodeFeed(loc)
          else
            _posterGrid(loc),
          SliverToBoxAdapter(
            child: SizedBox(
              height: bottom,
              child: _loadingMore
                  ? Padding(
                      padding: const EdgeInsets.only(top: 20),
                      child: Center(
                        child: SizedBox(
                          width: 22,
                          height: 22,
                          child: AppLoading(),
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _episodeFeed(AppLocalizations loc) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      sliver: SliverList.separated(
        itemCount: _items.length,
        separatorBuilder: (context, i) => const SizedBox(height: 10),
        itemBuilder: (context, i) {
          final it = _items[i];
          return _EpisodeReleaseRow(
            item: it,
            timeLabel: it.airingAt != null ? _relative(loc, it.airingAt) : '',
          );
        },
      ),
    );
  }

  Widget _posterGrid(AppLocalizations loc) {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      sliver: SliverGrid(
        gridDelegate: CatalogGrid(context, metadata: false),
        delegate: SliverChildBuilderDelegate((context, i) {
          final it = _items[i];
          return AndroidPosterCard(
            id: it.id,
            title: it.title,
            cover: it.cover,
            rating: it.rating,
            isAnime: !it.isManga,
            badgeText: loc.badgeNew,
          );
        }, childCount: _items.length),
      ),
    );
  }
}

class _EpisodeReleaseRow extends StatelessWidget {
  final UpdateItem item;
  final String timeLabel;

  const _EpisodeReleaseRow({required this.item, required this.timeLabel});

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    return AppCard(
      padding: const EdgeInsets.symmetric(vertical: 4),
      border: false,
      color: Colors.transparent,
      radius: AppRadius.md,
      onTap: () =>
          AndroidRoutes.push(context, Info(id: item.id, episode: item.episode)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FluentPoster(
            url: item.cover,
            width: 72,
            height: 108,
            radius: AppRadius.md,
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  item.episode != null
                      ? loc.cbEpisodeNumber(item.episode!)
                      : loc.badgeNew,
                  style: palette.typography.caption.copyWith(
                    color: palette.accent,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  item.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: palette.typography.bodyStrong,
                ),
                if (timeLabel.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(timeLabel, style: palette.typography.caption),
                ],
              ],
            ),
          ),
          AppIcon(
            AppIcons.playCircle,
            size: AppIconSize.lg,
            color: palette.accent,
          ),
        ],
      ),
    );
  }
}
