part of 'androidHomePage.dart';

class _Watching extends StatelessWidget {
  const _Watching({
    required this.width,
    required this.gutter,
    required this.onLibrary,
  });
  final double width;
  final double gutter;
  final VoidCallback onLibrary;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final history = context.select(
      (MainNavProvider p) => p.recentlyWatched.items,
    );
    return ValueListenableBuilder<Map<String, dynamic>?>(
      valueListenable: ResumeSession.notifier,
      builder: (context, session, _) {
        final recent = history
            .where(
              (item) =>
                  (item.id > 0 || item.sourceKey != null) &&
                  item.inProgress &&
                  !item.matchesSession(session),
            )
            .take(40)
            .toList(growable: false);
        final count = recent.length + (session == null ? 0 : 1);
        if (count == 0) return const SizedBox.shrink();
        final available = width - 2 * gutter;
        final cardWidth = count == 1
            ? available.clamp(0.0, 360.0)
            : (available - 32).clamp(212.0, 292.0);
        return AppRail(
          title: loc.homeContinueWatching,
          gutter: gutter,
          actionLabel: loc.homeViewAll,
          onAction: onLibrary,
          height: ResumeCard.height(context, banner: session != null),
          itemCount: count,
          itemBuilder: (context, index) {
            if (session != null && index == 0) {
              return SizedBox(
                width: cardWidth,
                child: ResumeCard.session(
                  context,
                  session: session,
                  onTap: () {
                    if (context.read<MainNavProvider>().isAndroid) {
                      AndroidRoutes.openWatchFromSession(context, session);
                    } else {
                      MiniResumePlayer.resume(context, session);
                    }
                  },
                ),
              );
            }
            final item = recent[index - (session == null ? 0 : 1)];
            return SizedBox(
              width: cardWidth,
              child: ResumeCard(
                cover: item.coverImage,
                title: item.title,
                subtitle: historyLabel(loc, item),
                progress: item.progress,
                onTap: () => openHistoryItem(context, item),
              ),
            );
          },
        );
      },
    );
  }
}

class _Episodes extends StatelessWidget {
  const _Episodes({
    required this.width,
    required this.gutter,
    required this.onUpdates,
  });
  final double width;
  final double gutter;
  final VoidCallback onUpdates;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final (fallback, items) = context.select(
      (MainNavProvider p) => (p.fallbackOngoing, p.recentlyUpdatedListData),
    );
    if (fallback.isNotEmpty) {
      final ongoing = fallback
          .skip(_fallbackHeroCount(fallback.length))
          .toList(growable: false);
      if (ongoing.isEmpty) return const SizedBox.shrink();
      final size = _posterWidth(context, width) * catalogScale;
      return AppRail(
        title: loc.subIndoOngoing,
        gutter: gutter,
        height: size * 1.5 + posterCaptionHeight(context),
        itemCount: ongoing.length,
        itemBuilder: (context, i) => SizedBox(
          width: size,
          child: AndroidLangCard(
            anime: ongoing[i],
            onTap: () => _openFallback(context, ongoing[i]),
          ),
        ),
      );
    }
    if (items.isEmpty) return const SizedBox.shrink();
    final scaler = MediaQuery.textScalerOf(context);
    final rows = items.length.clamp(1, 3);
    final rowHeight = (16 + scaler.scale(14) * 2.6 + scaler.scale(12) * 1.35)
        .clamp(68.0, double.infinity);
    final columns = (items.length / rows).ceil();
    final usable = width - 2 * gutter;
    final visible = (usable / (180 + scaler.scale(14) * 8)).floor().clamp(
      1,
      columns,
    );
    final columnWidth =
        (usable - (visible - 1) * 12 - (columns > visible ? 24 : 0)) / visible;
    return AppRail(
      title: loc.tabTerbaruEpisodes,
      actionLabel: loc.homeViewAll,
      onAction: onUpdates,
      gutter: gutter,
      height: rowHeight * rows,
      itemCount: columns,
      itemBuilder: (context, column) => SizedBox(
        width: columnWidth,
        child: Column(
          children: [
            for (
              var i = column * rows;
              i < (column + 1) * rows && i < items.length;
              i++
            )
              SizedBox(
                height: rowHeight,
                child: _EpisodeTile(item: items[i]),
              ),
          ],
        ),
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({required this.item});
  final RecentlyUpdatedResult item;
  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final palette = context.appColors;
    final rating = item.rating ?? 0;
    final banner = item.banner;
    return AppPressable(
      onTap: () =>
          AndroidRoutes.push(context, Info(id: item.id, episode: item.episode)),
      transparentSurface: true,
      child: Row(
        children: [
          FluentPoster(
            url: banner == null || banner.isEmpty ? item.cover : banner,
            width: 92,
            height: 52,
            radius: AppRadius.sm,
            alignment: const Alignment(0, -.48),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  pickTitle(item.title),
                  style: palette.typography.bodyStrong.copyWith(
                    fontSize: 14,
                    height: 1.25,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        loc.cbEpisodeNumber(item.episode),
                        style: palette.typography.caption,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (rating > 0) ...[
                      const SizedBox(width: 8),
                      AppIcon(
                        AppIcons.star,
                        size: AppIconSize.xs,
                        color: palette.textSub,
                      ),
                      Flexible(
                        child: Text(
                          (rating / 10).toStringAsFixed(1),
                          style: palette.typography.caption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          AppIcon(
            AppIcons.arrowRight01,
            color: palette.textSub,
            size: AppIconSize.sm,
          ),
        ],
      ),
    );
  }
}

double _posterWidth(BuildContext context, double width) {
  final usable = width - 2 * AppSpacing.gutter(width);
  final minimum = (MediaQuery.textScalerOf(context).scale(14) * 5.5).clamp(
    104.0,
    160.0,
  );
  final preferred = width < NovaResponsive.mediumWidth
      ? (usable - 2 * AppSpacing.md) / 2.6
      : usable / 5.5;
  return preferred.clamp(minimum, 160.0);
}

Set<int> _featuredIds(BuildContext context) {
  final (trending, episodes, planned, history) = context.select(
    (MainNavProvider p) => (
      p.trendingList,
      p.recentlyUpdatedListData,
      p.plannedList.items,
      p.recentlyWatched.items,
    ),
  );
  return {
    for (final item in trending.take(_heroLimit)) item.id,
    for (final item in episodes) item.id,
    for (final item in planned) item.id,
    for (final item in history)
      if (item.inProgress) item.id,
  };
}

enum _RailKind { recommended, airing, planned }

class _AnimeRail extends StatelessWidget {
  const _AnimeRail({
    required this.kind,
    required this.width,
    required this.gutter,
  });
  final _RailKind kind;
  final double width;
  final double gutter;

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final provider = context.read<MainNavProvider>();
    final size = _posterWidth(context, width);
    final height =
        size * catalogScale * 1.5 +
        posterCaptionHeight(context, metadata: kind != _RailKind.recommended);
    if (kind == _RailKind.recommended) {
      final (recommendations, loading, loggedIn) = context.select(
        (MainNavProvider p) =>
            (p.recommendedListData, p.discoverLoading, p.loggedIn),
      );
      final seen = _featuredIds(context);
      final recs = [
        for (final item in recommendations)
          if (seen.add(item.id)) item,
      ];
      if (recs.isEmpty)
        return loading
            ? _LoadingRail(gutter: gutter, width: width)
            : const SizedBox.shrink();
      return AppRail(
        title: loggedIn ? loc.homeForYou : loc.discoverRecommended,
        gutter: gutter,
        height: height,
        itemCount: recs.length,
        itemBuilder: (context, i) => AndroidPosterCard(
          id: recs[i].id,
          title: pickTitle(recs[i].title),
          cover: recs[i].cover,
          rating: recs[i].rating,
          width: size,
        ),
      );
    }
    final planned = kind == _RailKind.planned;
    final (source, state, fallback, discoveryFailed) = context.select((
      MainNavProvider p,
    ) {
      final data = planned ? p.plannedList : p.currentlyAiring;
      return (data.items, data.state, p.usingFallbackSource, p.discoverFailed);
    });
    final seen = planned ? <int>{} : _featuredIds(context);
    if (!planned) {
      final recommendations = context.select(
        (MainNavProvider p) => p.recommendedListData,
      );
      for (final item in recommendations) {
        seen.add(item.id);
      }
    }
    final items = [
      for (final item in source)
        if (seen.add(item.id)) item,
    ];
    if (items.isEmpty) {
      if (source.isNotEmpty || planned || fallback)
        return const SizedBox.shrink();
      if (state.isLoading) return _LoadingRail(gutter: gutter, width: width);
      if (state.isError && !discoveryFailed) {
        return AndroidStateView.error(
          onAction: provider.refreshHome,
          compact: true,
        );
      }
      return const SizedBox.shrink();
    }
    return AppRail(
      title: planned ? loc.homeFromYourPlanned : loc.discoverThisSeason,
      gutter: gutter,
      height: height,
      itemCount: items.length,
      itemBuilder: (context, i) {
        final item = items[i];
        return Selector<MainNavProvider, int?>(
          selector: (_, feed) => feed.watchedEpisodes(item.id),
          builder: (_, watched, _) => AndroidPosterCard(
            id: item.id,
            title: pickTitle(item.title),
            cover: item.coverImage,
            width: size,
            rating: item.rating,
            watched: watched,
            total: item.totalEpisodes,
            subText: item.totalEpisodes == null
                ? null
                : loc.sidEpisodesCount('${item.totalEpisodes}'),
          ),
        );
      },
    );
  }
}

class _LoadingRail extends StatelessWidget {
  const _LoadingRail({required this.gutter, required this.width});
  final double gutter;
  final double width;
  @override
  Widget build(BuildContext context) {
    final size = _posterWidth(context, width) * catalogScale;
    return KumaShimmer(
      child: Padding(
        padding: EdgeInsets.fromLTRB(gutter, AppSpacing.sectionGap, gutter, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const ShimmerBox(width: 152, height: 18),
            const SizedBox(height: 12),
            SizedBox(
              height: size * 1.5 + posterCaptionHeight(context),
              child: ListView.separated(
                physics: const NeverScrollableScrollPhysics(),
                scrollDirection: Axis.horizontal,
                itemCount: (width / size).ceil(),
                separatorBuilder: (_, _) => const SizedBox(width: 12),
                itemBuilder: (_, _) =>
                    SizedBox(width: size, child: const CatalogPosterSkeleton()),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
