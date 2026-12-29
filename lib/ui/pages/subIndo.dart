import 'package:material_ui/material_ui.dart';
import 'package:pull_to_refresh/pull_to_refresh.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/core/anime/providers/animeLangSource.dart';
import 'package:kumaanime/core/anime/providers/otakudesu.dart';
import 'package:kumaanime/core/anime/providers/subIndoTypes.dart';
import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/ui/models/providers/catalogController.dart';
import 'package:kumaanime/ui/models/providers/subIndoCatalog.dart';
import 'package:kumaanime/ui/models/widgets/cards/catalogSpotlight.dart';
import 'package:kumaanime/ui/models/widgets/cards/subIndoCard.dart';
import 'package:kumaanime/ui/models/widgets/cards/subIndoSpotlight.dart';
import 'package:kumaanime/ui/models/widgets/skeletons/offlineState.dart';
import 'package:kumaanime/ui/pages/subIndoDetail.dart';
import 'package:kumaanime/ui/pages/settingPages/common.dart';

class SubIndoPage extends StatefulWidget {
  final AnimeLangSource? source;
  final String? pageTitle;
  final String? searchHint;

  final bool isTab;

  const SubIndoPage({
    super.key,
    this.source,
    this.pageTitle,
    this.searchHint,
    this.isTab = false,
  });

  @override
  State<SubIndoPage> createState() => _SubIndoPageState();
}

class _SubIndoPageState extends State<SubIndoPage> {
  late final _catalog = SubIndoCatalog(
    widget.source ?? OtakuDesu(),
    isOnline: NetworkCheck.isOnline,
    desktop: true,
  );
  final _refreshController = RefreshController();
  final _loadingGenres = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    _load(_catalog.reload(fromCache: true));
  }

  @override
  void dispose() {
    _catalog.pages.dispose();
    _loadingGenres.dispose();
    _refreshController.dispose();
    super.dispose();
  }

  Future<void> _load(Future<CatalogLoad> request, {bool more = false}) async {
    final result = await request;
    if (!mounted || result == CatalogLoad.superseded) return;
    if (more) {
      if (result == CatalogLoad.loaded) {
        _refreshController.loadComplete();
      } else {
        _refreshController.loadFailed();
      }
      return;
    }
    if (result == CatalogLoad.loaded) {
      _refreshController.refreshCompleted();
    } else {
      _refreshController.refreshFailed();
    }
  }

  void _refresh() => _load(_catalog.reload());

  void _select(SubIndoMode mode, {SubIndoGenre? genre}) {
    setState(() {
      _load(_catalog.select(mode, genre: genre));
    });
  }

  void _openDetail(SubIndoAnime anime) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (context) => SubIndoDetailPage(
          animeId: anime.animeId,
          source: _catalog.source,
        ),
      ),
    );
  }

  Future<void> _showGenresBottomSheet() async {
    if (_loadingGenres.value) return;
    _loadingGenres.value = true;
    final List<SubIndoGenre> genres;
    try {
      genres = await _catalog.genres.load();
    } catch (_) {
      if (mounted) AppNotification.error(AppLocalizations.of(context).stateError);
      return;
    } finally {
      if (mounted) _loadingGenres.value = false;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTokens.sheet,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                AppLocalizations.of(context).subIndoGenres,
                style: TextStyle(
                  color: AppTokens.text,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 12),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final genre in genres)
                        _fluentFilterChip(
                          label: genre.title,
                          selected: _catalog.genre?.genreId == genre.genreId,
                          icon: AppIcons.grid,
                          onSelected: (selected) {
                            Navigator.pop(context);
                            if (selected) _select(SubIndoMode.genre, genre: genre);
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildErrorState(AppLocalizations loc) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AppIcon(AppIcons.alertCircle, size: AppIconSize.illustration, color: AppTokens.textSub),
          const SizedBox(height: 12),
          Text(
            loc.subIndoLoadError,
            textAlign: TextAlign.center,
            style: TextStyle(color: AppTokens.text, fontSize: 16),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: _refresh,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.accent,
              foregroundColor: AppTokens.onAccent,
            ),
            child: Text(loc.retry),
          ),
        ],
      ),
    );
  }

  Widget _buildOfflineState(AppLocalizations loc) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wifi_off_rounded, size: 55, color: AppTokens.textSub),
          const SizedBox(height: 12),
          Text(
            loc.stateOffline,
            style: TextStyle(color: AppTokens.text, fontSize: 16, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Text(
            loc.stateOfflineSub,
            style: TextStyle(color: AppTokens.textSub, fontSize: 13),
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: _refresh,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTokens.accent,
              foregroundColor: AppTokens.onAccent,
            ),
            child: Text(loc.retry),
          ),
        ],
      ),
    );
  }

  Widget _buildFluentPivotBar(AppLocalizations loc) {
    final genre = _catalog.genre;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (mode, label, icon) in [
              (SubIndoMode.ongoing, loc.subIndoOngoing, AppIcons.play),
              (SubIndoMode.completed, loc.subIndoCompleted, AppIcons.checkmarkCircle01),
            ]) ...[
              _fluentFilterChip(
                label: label,
                selected: _catalog.mode == mode,
                icon: icon,
                onSelected: (_) => _select(mode),
              ),
              const SizedBox(width: 8),
            ],
            ValueListenableBuilder<bool>(
              valueListenable: _loadingGenres,
              builder: (context, loading, _) => _fluentFilterChip(
                label: genre?.title ?? loc.subIndoGenres,
                selected: genre != null,
                icon: AppIcons.slidersHorizontal,
                avatar: loading
                    ? const SizedBox(width: 14, height: 14, child: AppLoading())
                    : null,
                onSelected: (_) => _showGenresBottomSheet(),
                trailing: genre == null
                    ? null
                    : GestureDetector(
                        onTap: () => _select(SubIndoMode.ongoing),
                        child: Padding(
                          padding: const EdgeInsets.only(left: 6),
                          child: Icon(Icons.close_rounded, size: 14, color: AppTokens.onAccent),
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(AppLocalizations loc) {
    final pages = _catalog.pages;
    final items = pages.items;
    final spotlight = _catalog.mode != SubIndoMode.genre;
    if (pages.loading) {
      return KumaShimmer(
        child: CustomScrollView(
          slivers: [
            if (spotlight) const SliverToBoxAdapter(child: CatalogSpotlightSkeleton()),
            const CatalogSliverSkeleton(),
          ],
        ),
      );
    }
    if (pages.offline) return _buildOfflineState(loc);
    if (pages.failure != null) return _buildErrorState(loc);
    return SmartRefresher(
      controller: _refreshController,
      enablePullUp: pages.hasNextPage,
      onRefresh: _refresh,
      onLoading: () => _load(pages.loadMore(), more: true),
      header: WaterDropMaterialHeader(
        backgroundColor: AppTokens.layer,
        color: AppTokens.accent,
      ),
      child: CustomScrollView(
        slivers: [
          if (items.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Text(
                  loc.subIndoEmpty,
                  style: TextStyle(color: AppTokens.textSub, fontSize: 14),
                ),
              ),
            )
          else ...[
            if (spotlight)
              SliverToBoxAdapter(
                child: SubIndoSpotlight(
                  items: items,
                  count: items.length.clamp(0, 8),
                  eyebrow: loc.subIndoPopular,
                  onOpen: _openDetail,
                ),
              ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              sliver: SliverGrid.builder(
                gridDelegate: CatalogGrid(context),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final anime = items[index];
                  return SubIndoCard(
                    anime: anime,
                    isSubIndo: _catalog.source is OtakuDesu,
                    onTap: () => _openDetail(anime),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    return Scaffold(
      backgroundColor: context.appColors.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.isTab)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                child: topRow(
                  context,
                  widget.pageTitle ?? (_catalog.source is OtakuDesu ? loc.subIndo : loc.subEng),
                ),
              ),
            _buildFluentPivotBar(loc),
            Expanded(
              child: ListenableBuilder(
                listenable: _catalog.pages,
                builder: (context, _) => _content(loc),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _fluentFilterChip({
    required String label,
    required bool selected,
    Object? icon,
    Widget? avatar,
    required ValueChanged<bool> onSelected,
    Widget? trailing,
  }) {
    return FilterChip(
      showCheckmark: false,
      avatar: avatar ?? (icon != null
          ? AppIcon(
              icon,
              size: AppIconSize.sm,
              color: selected ? AppTokens.onAccent : AppTokens.textSub,
            )
          : null),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: TextStyle(
              color: selected ? AppTokens.onAccent : AppTokens.text,
              fontWeight: FontWeight.bold,
              fontSize: 13,
            ),
          ),
          if (trailing != null) trailing,
        ],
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
}
