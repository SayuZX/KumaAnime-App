part of 'androidHomePage.dart';

const _heroLimit = 6;
int _fallbackHeroCount(int count) => (count ~/ 3).clamp(1, _heroLimit);

class _HomeSpotlight extends StatefulWidget {
  const _HomeSpotlight();
  @override
  State<_HomeSpotlight> createState() => _HomeSpotlightState();
}

class _HomeSpotlightState extends State<_HomeSpotlight> {
  final _hero = PageController(keepPage: false);
  int _page = 0;

  @override
  void dispose() {
    _hero.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (items, fallback, loading, failed) = context.select(
      (MainNavProvider p) => (
        p.trendingList,
        p.fallbackOngoing,
        p.discoverLoading,
        p.discoverFailed,
      ),
    );
    if (items.isEmpty && fallback.isEmpty) {
      if (loading) return const CatalogSpotlightSkeleton();
      if (failed) {
        return AndroidStateView.error(
          body: loc.homeHeroUnavailable,
          compact: true,
          onAction: context.read<MainNavProvider>().loadDiscoverItems,
        );
      }
      return AndroidStateView.empty(
        body: loc.homeHeroUnavailable,
        compact: true,
        actionLabel: loc.retry,
        onAction: context.read<MainNavProvider>().loadDiscoverItems,
      );
    }
    final count = items.isNotEmpty
        ? items.length.clamp(1, _heroLimit)
        : _fallbackHeroCount(fallback.length);
    return CatalogCarousel(
      decoration: const SeasonalBannerDecoration(),
      campaign: const Nova2027Decoration(),
      controller: _hero,
      page: _page.clamp(0, count - 1),
      count: count,
      interval: isLowBattery ? null : const Duration(seconds: 7),
      onPageChanged: (index) => setState(() => _page = index),
      builder: (context, index) {
        if (items.isNotEmpty) {
          final item = items[index];
          return _HeroCard(key: ValueKey(item.id), item: item);
        }
        final anime = fallback[index];
        return CatalogSpotlight(
          posterOnly: true,
          artwork: LayoutBuilder(
            builder: (context, box) => FluentPoster(
              url: anime.poster,
              width: box.maxWidth,
              radius: 0,
              alignment: const Alignment(0, -.48),
            ),
          ),
          title: anime.title,
          eyebrow: loc.subIndoOngoing,
          details: anime.genres.take(3).map((g) => g.title).toList(),
          action: loc.adInfoTable,
          onOpen: () => _openFallback(context, anime),
        );
      },
    );
  }
}

void _openFallback(BuildContext context, SubIndoAnime anime) =>
    AndroidRoutes.push(
      context,
      AndroidLangDetailPage(animeId: anime.animeId, source: OtakuDesu()),
    );

class _HeroCard extends StatefulWidget {
  final TrendingResult item;
  const _HeroCard({super.key, required this.item});

  @override
  State<_HeroCard> createState() => _HeroCardState();
}

class _HeroCardState extends State<_HeroCard> {
  bool _adding = false;

  Future<void> _add() async {
    if (_adding) return;
    final loc = AppLocalizations.of(context);
    setState(() => _adding = true);
    final result = await addToPlanned(
      widget.item.id,
      pickTitle(widget.item.title),
      widget.item.cover,
    );
    if (!mounted) return;
    setState(() => _adding = false);
    switch (result) {
      case QuickListResult.added:
        AppNotification.success(loc.homeAddedToList);
        break;
      case QuickListResult.alreadyPresent:
        AppNotification.info(loc.homeAlreadyInList);
        break;
      case QuickListResult.failed:
        AppNotification.error(loc.homeAddFailed);
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final item = widget.item;
    final useCover = item.banner?.isEmpty ?? true;
    return CatalogSpotlight(
      posterOnly: useCover,
      artwork: LayoutBuilder(
        builder: (context, box) {
          return FluentPoster(
            url: useCover ? item.cover : item.banner,
            width: box.maxWidth,
            radius: 0,
            alignment: useCover ? const Alignment(0, -.6) : Alignment.center,
          );
        },
      ),
      title: pickTitle(item.title),
      eyebrow: loc.homeTrending,
      rating: (item.rating ?? 0) > 0
          ? (item.rating! / 10).toStringAsFixed(1)
          : null,
      details: item.genres.whereType<String>().take(3).toList(),
      action: loc.adInfoTable,
      onOpen: () => AndroidRoutes.push(context, Info(id: item.id)),
      secondary: _adding
          ? Semantics(
              label: loc.homeAddToList,
              child: const Padding(
                padding: EdgeInsets.all(12),
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              ),
            )
          : IconButton(
              tooltip: loc.homeAddToList,
              onPressed: _add,
              padding: EdgeInsets.zero,
              icon: const DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black54,
                ),
                child: Padding(
                  padding: EdgeInsets.all(AppSpacing.sm),
                  child: AppIcon(
                    AppIcons.add01,
                    size: AppIconSize.md,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
    );
  }
}
