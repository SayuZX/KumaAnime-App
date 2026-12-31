import 'dart:async';

import 'package:kumaanime/core/ui/notifications/app_notification.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/features/nchat/calls/rooms/call_rooms.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/admin.dart';
import '../content.dart';
import '../downloads/downloads.dart';
import '../playback/playback.dart';
import '../playback/policy.dart' show playableEpisode;
import '../playback/official_edition.dart' show approvedEditionUrl, officialEdition;
import '../reader/reader.dart';
import '../tracking/tracking.dart';
import 'cards.dart';
import 'catalog.dart';
import 'detail_loader.dart';
import 'discovery.dart';
import 'discovery_labels.dart';
import 'metadata.dart';
import 'presentation.dart';
import 'share.dart';
import 'shelves.dart';
import 'units.dart';

class NovaContentDetailPage extends StatefulWidget {
  const NovaContentDetailPage({
    super.key,
    required this.id,
    this.initial,
    this.heroTag,
    this.repository,
  });
  final String id;
  final ContentItem? initial;
  final Object? heroTag;
  final ContentRepository? repository;
  @override
  State<NovaContentDetailPage> createState() => _DetailsState();
}

enum _DramaSection { episodes, about, related }

class _DetailsState extends State<NovaContentDetailPage> {
  late final _repo = widget.repository ?? ContentRepository.instance;
  final _tracking = ContentTracking.instance;
  late List<ContentData> _alternatives =
      widget.initial?.rows('providers') ?? const [];
  final _scroll = ScrollController();
  late String _id = widget.id;
  late ContentItem? _item = widget.initial;
  UnitCatalog? _catalog;
  Completer<void>? _signal;
  List<ContentItem> _similar = const [];
  Future<String?>? _distributor;
  String? _error;
  bool _substituted = false;
  bool _switching = false;
  _DramaSection _section = _DramaSection.episodes;
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_more);
    unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    _catalog?.dispose();
    _signal?.complete();
    super.dispose();
  }

  void _more() {
    final catalog = _catalog;
    if (catalog != null &&
        (!catalog.item.isDrama || _section == _DramaSection.episodes) &&
        !catalog.failed &&
        _scroll.position.extentAfter < 360)
      unawaited(catalog.load());
  }

  Future<void> _load({bool refresh = false, String? provider}) async {
    if (removedCodes.contains(_error) && provider == null) return;
    _signal?.complete();
    final signal = _signal = Completer<void>();
    if (provider != null) {
      _id = provider;
      _scroll.jumpTo(0);
    }
    setState(() {
      _error = null;
      _switching = _item != null && _item!.id != _id;
    });
    try {
      final detail = await fetchDetail(
        _repo,
        _id,
        _alternatives,
        refresh: refresh,
        cancellation: signal.future,
      );
      if (signal.isCompleted) return;
      final initial = widget.initial;
      final supplements = <String, dynamic>{
        if (initial != null && initial.id == detail.id)
          for (final key in [
            'latestChapter',
            'latestChapterDate',
            'nextEpisode',
            'scheduledEpisode',
            'collections',
          ])
            if (initial.data[key] != null && detail.data[key] == null)
              key: initial.data[key],
      };
      final result = supplements.isEmpty
          ? detail
          : ContentItem.fromMap({...detail.data, ...supplements});
      final editions = result.rows('providers');
      _alternatives = {
        for (final row in _alternatives) row['id']: row,
        for (final row in editions) row['id']: row,
        result.id: {
          'id': result.id,
          'provider': result.provider,
          'providerName': result.text('providerName').isEmpty
              ? result.provider
              : result.text('providerName'),
          'playable': result.data['playable'] == true,
        },
      }.values.toList(growable: false);
      final catalog = UnitCatalog(result, _repo);
      final previous = _catalog;
      setState(() {
        if (_item?.id != result.id || _section == _DramaSection.related) {
          _section = _DramaSection.episodes;
        }
        _switching = false;
        _substituted = result.id != _id;
        _id = result.id;
        _item = result;
        _catalog = catalog;
        _similar = const [];
        _distributor = result.isDrama && result.data['playable'] != true
            ? officialEdition(result, abortTrigger: signal.future)
            : null;
      });
      previous?.dispose();
      unawaited(_tracking.remember(result));
      if (catalog.nextPage != null) unawaited(catalog.load());
      if (result.related.isEmpty &&
          (result.isDrama || result.genres.isNotEmpty)) {
        unawaited(_loadSimilar(result, signal));
      }
    } on ContentFailure catch (e) {
      if (signal.isCompleted) return;
      if (removedCodes.contains(e.code) && _switching && _catalog != null) {
        final rejected = _id;
        setState(() {
          _alternatives = _alternatives
              .where((row) => row['id'] != rejected)
              .toList();
          _id = _item!.id;
          _switching = false;
        });
        AppNotification.warning(AppLocalizations.of(context).nvpRights);
        return;
      }
      if (removedCodes.contains(e.code)) {
        _catalog?.dispose();
        _catalog = null;
        _item = null;
      }
      setState(() {
        _error = e.code;
        _switching = false;
      });
    }
  }

  Future<void> _loadSimilar(ContentItem item, Completer<void> signal) async {
    try {
      final page = await _repo.search(
        kind: item.kind.name,
        filters: {
          if (item.isDrama) 'collection': 'asian-drama',
          if (item.genres.isNotEmpty) 'genre': item.genres.first,
        },
        abortTrigger: signal.future,
      );
      if (!signal.isCompleted)
        setState(
          () => _similar = page.items
              .where((i) => i.id != item.id && !_tracking.hidden(i.id))
              .toList(),
        );
    } on ContentFailure {
      /* Related titles must not block opening an available item. */
    }
  }

  void _explore(String field, String value) {
    final drama = _item?.isDrama == true;
    openBrowsePage(
      context,
      NovaContentPage(
        kind: drama ? 'series' : 'all',
        repository: _repo,
        filters: {
          if (drama && field != 'collection') 'collection': 'asian-drama',
          if (field == 'genre') 'genres': [value] else field: value,
        },
      ),
    );
  }

  void _open(ContentUnit unit) {
    final catalog = _catalog!;
    if (!(catalog.item.readable
        ? playableUnit(catalog.item, unit)
        : playableEpisode(catalog.item, unit))) {
      if (unit.url.isNotEmpty) unawaited(openSource(context, unit.url));
      return;
    }
    final page = catalog.item.readable
        ? NovaReaderPage(
            item: catalog.item,
            unit: unit,
            repository: _repo,
            units: catalog.all,
            nextPage: catalog.nextPage,
          )
        : NovaPlaybackPage(
            item: catalog.item,
            unit: unit,
            nextPage: catalog.nextPage,
            season: catalog.serverSeason,
            repository: _repo,
            units: catalog.episodes,
          );
    unawaited(openBrowsePage(context, page));
  }

  void _released() {
    if (mounted) unawaited(_load(refresh: true));
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final item = _item;
    final catalog = _catalog;
    final drama = item?.isDrama == true;
    final colors = context.appColors;
    final padding = EdgeInsets.symmetric(
      horizontal: AppSpacing.gutter(MediaQuery.sizeOf(context).width),
    );
    Widget block(Widget child) => SliverPadding(
      padding: padding,
      sliver: SliverToBoxAdapter(child: child),
    );
    return Scaffold(
      backgroundColor: colors.background,
      appBar: AppBar(
        title: Text(
          drama ? l.dramaTitle : item?.title ?? l.cbDiscover,
          style: colors.typography.subtitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (item != null) ...[
            AppIconButton(
              icon: AppIcons.share01,
              tooltip: l.cbShare,
              onPressed: () => shareContent(context, item),
            ),
            AppIconButton(
              icon: AppIcons.flag02,
              tooltip: l.cbReport,
              onPressed: () => reportContent(context, item),
            ),
          ],
        ],
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 880),
            child: RefreshIndicator(
              onRefresh: () => _load(refresh: true),
              child: ListenableBuilder(
                listenable: Listenable.merge([_tracking, catalog]),
                builder: (context, _) {
                  final schedule = item == null || drama
                      ? null
                      : upcoming(item);
                  final release = schedule?.release;
                  final hasRelated =
                      drama &&
                      (_similar.any((other) => !_tracking.hidden(other.id)) ||
                          item!.related.any(
                            (other) =>
                                other.id != item.id &&
                                !_tracking.hidden(other.id),
                          ));
                  final section =
                      _section == _DramaSection.related && !hasRelated
                      ? _DramaSection.episodes
                      : _section;
                  final showUnits = !drama || section == _DramaSection.episodes;
                  return CustomScrollView(
                    controller: _scroll,
                    physics: const AlwaysScrollableScrollPhysics(),
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (item != null)
                        SliverToBoxAdapter(
                          child: NovaContentBanner(
                            item: item,
                            heroTag: item.id == widget.id
                                ? widget.heroTag
                                : null,
                          ),
                        ),
                      if (_switching) block(const LinearProgressIndicator()),
                      if (_substituted && item != null)
                        block(
                          Text(
                            l.cbFallback(
                              item.text('providerName').isEmpty
                                  ? item.provider
                                  : item.text('providerName'),
                            ),
                            style: colors.typography.bodySub,
                          ),
                        ),
                      if (_error != null)
                        block(
                          NovaContentError(
                            message: removedCodes.contains(_error)
                                ? l.cbRemoved
                                : l.cbLoadError,
                            onRetry: removedCodes.contains(_error)
                                ? null
                                : () => _load(refresh: true),
                          ),
                        )
                      else if (catalog == null)
                        block(
                          const KumaShimmer(
                            child: Column(
                              children: [
                                ShimmerBox(height: 174),
                                SizedBox(height: AppSpacing.sm),
                                ShimmerBox(height: 44),
                                SizedBox(height: AppSpacing.sm),
                                ShimmerBox(height: 90),
                              ],
                            ),
                          ),
                        ),
                      if (item != null) ...[
                        block(
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const SizedBox(height: AppSpacing.md),
                              if (item.silentEdition)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                                  child: Row(
                                    spacing: AppSpacing.sm,
                                    children: [
                                      const Icon(Icons.volume_off_outlined, size: AppIconSize.sm),
                                      Expanded(
                                        child: Text(
                                          '${l.silentFilm} · ${l.nvpAudioEmpty}',
                                          style: context.appColors.typography.bodySub,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              if (catalog != null) _primary(l, catalog),
                              if (drama)
                                DramaOverview(
                                  key: ValueKey(('overview', item.id)),
                                  item: item,
                                  episodes: catalog?.ordered ?? item.units,
                                  onRelease: _released,
                                )
                              else if (release != null &&
                                  release.isAfter(DateTime.now()))
                                Padding(
                                  padding: AppSpacing.cardInsets,
                                  child: ReleaseClock(
                                    release: release,
                                    dateOnly: dayOnly(schedule!),
                                    label: l.unitTitle(schedule, item.readable),
                                    onRelease: _released,
                                  ),
                                ),
                              if (!_switching && _distributor != null)
                                FutureBuilder<String?>(
                                  key: ValueKey(('distributor', item.id)),
                                  future: _distributor,
                                  builder: (context, snapshot) {
                                    final link = snapshot.data;
                                    if (link == null || !approvedEditionUrl(link)) {
                                      return const SizedBox.shrink();
                                    }
                                    final host = Uri.parse(link).host.replaceFirst(RegExp(r'^www\.'), '');
                                    return AppButton.secondary(
                                      label: l.openDistributor(host),
                                      icon: AppIcons.arrowUpRight01,
                                      onPressed: () => openSource(context, link),
                                    );
                                  },
                                ),
                              if (item.trailer.isNotEmpty)
                                AppButton.secondary(
                                  label: l.cbTrailer,
                                  icon: AppIcons.playCircle,
                                  onPressed: () =>
                                      openSource(context, item.trailer),
                                ),
                              ContentTrackingActions(
                                key: ValueKey(('tracking', item.id)),
                                item: item,
                              ),
                              if (drama)
                                NovaTabBar<_DramaSection>(
                                  values: [
                                    _DramaSection.episodes,
                                    _DramaSection.about,
                                    if (hasRelated) _DramaSection.related,
                                  ],
                                  selected: section,
                                  labelOf: (section) => switch (section) {
                                    _DramaSection.episodes => l.cbEpisodes,
                                    _DramaSection.about => l.adAboutTab,
                                    _DramaSection.related => l.imRelated,
                                  },
                                  onChanged: (next) {
                                    if (next == section) return;
                                    if (catalog != null &&
                                        catalog.search.isNotEmpty) {
                                      catalog.change(term: '');
                                    }
                                    setState(() => _section = next);
                                  },
                                ),
                              if (!drama || section == _DramaSection.about) ...[
                                ProviderCredits(
                                  item: item,
                                  alternatives: _alternatives,
                                  onProvider: (id) => _load(provider: id),
                                ),
                                DetailMetadata(
                                  key: ValueKey(('metadata', item.id)),
                                  item: item,
                                  onExplore: _explore,
                                ),
                              ],
                              if (showUnits &&
                                  catalog != null &&
                                  catalog.all.isNotEmpty)
                                NovaDownloadCard(
                                  item: item,
                                  units: catalog.all,
                                ),
                              if (showUnits &&
                                  catalog != null &&
                                  (item.kind != ContentKind.movie ||
                                      catalog.all.length > 1))
                                UnitControls(
                                  key: ObjectKey(catalog),
                                  catalog: catalog,
                                ),
                            ],
                          ),
                        ),
                        if (showUnits && catalog != null) ...[
                          if (item.kind != ContentKind.movie ||
                              catalog.all.length > 1)
                            SliverPadding(
                              padding: padding,
                              sliver: SliverList.builder(
                                itemCount: catalog.visible.length,
                                itemBuilder: (context, index) {
                                  final unit = catalog.visible[index];
                                  final playable = item.readable
                                      ? playableUnit(item, unit)
                                      : playableEpisode(item, unit);
                                  final tap = playable || unit.url.isNotEmpty
                                      ? () => _open(unit)
                                      : null;
                                  return item.readable
                                      ? NovaChapterTile(
                                          key: ValueKey(unit.id),
                                          item: item,
                                          unit: unit,
                                          onTap: tap,
                                          onRelease: _released,
                                        )
                                      : NovaEpisodeTile(
                                          key: ValueKey(unit.id),
                                          item: item,
                                          unit: unit,
                                          onTap: tap,
                                          onRelease: _released,
                                        );
                                },
                              ),
                            ),
                          if (catalog.loading)
                            block(const LinearProgressIndicator())
                          else if (catalog.failed)
                            block(
                              NovaContentError(
                                message: l.cbUnitsError,
                                onRetry: catalog.load,
                              ),
                            )
                          else if (catalog.nextPage != null)
                            block(
                              AppButton.secondary(
                                label: l.cbMore,
                                onPressed: catalog.load,
                              ),
                            ),
                        ],
                        if (!drama || section == _DramaSection.related)
                          block(_Related(item: item, similar: _similar, repository: _repo)),
                      ],
                      const SliverToBoxAdapter(
                        child: SizedBox(height: AppSpacing.xxxl),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _primary(AppLocalizations l, UnitCatalog catalog) {
    final item = catalog.item;
    final last = _tracking.lastUnit(item.id);
    bool completed(String id) => _tracking.completed(item.id, id);
    if (catalog.needsResumePage(last, completed)) {
      return AppButton.primary(
        expand: true,
        label: catalog.failed ? l.cbRetry : l.cbContinueWatching,
        icon: AppIcons.play,
        loading: catalog.loading,
        onPressed: () async {
          final owner = _tracking.owner;
          await catalog.loadForResume(last, completed);
          if (!mounted ||
              _catalog != catalog ||
              catalog.failed ||
              catalog.season != null ||
              owner != _tracking.owner ||
              last != _tracking.lastUnit(item.id))
            return;
          final start = catalog.episodes.indexWhere((u) => u.id == last);
          if (start == -1) {
            AppNotification.warning(l.nvpRights);
            return;
          }
          final target = catalog.episodes
              .skip(start)
              .where((u) => !completed(u.id))
              .firstOrNull;
          if (target == null) {
            AppNotification.info(l.cbWatched);
          } else {
            _open(target);
          }
        },
      );
    }
    final rows = item.readable
        ? catalog.ordered
        : catalog.season == null
        ? catalog.episodes
        : catalog.episodes
              .where((e) => e.seasonOrder == catalog.season)
              .toList();
    final next = resumeUnit(item, rows, last, completed);
    if (next == null) {
      final edition = _alternatives
          .where(
            (row) =>
                row['playable'] == true &&
                row['id'] is String &&
                (row['id'] as String).isNotEmpty &&
                row['id'] != item.id,
          )
          .firstOrNull;
      if (edition != null) {
        return AppButton.primary(
          expand: true,
          label: l.cbProvider(
            (edition['providerName'] ?? edition['provider'] ?? edition['id'])
                .toString(),
          ),
          icon: AppIcons.film01,
          onPressed: _switching
              ? null
              : () => _load(provider: edition['id'] as String),
        );
      }
      if (catalog.loading) return const LinearProgressIndicator();
      if (catalog.failed || (item.isDrama && item.data['playable'] == true)) {
        return const SizedBox.shrink();
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            item.readable ? l.cbNoPages : l.cbNoPlayback,
            style: context.appColors.typography.bodySub,
          ),
          if (item.url.isNotEmpty)
            AppButton.secondary(
              label: l.cbSource,
              icon: AppIcons.arrowUpRight01,
              onPressed: () => openSource(context, item.url),
            ),
        ],
      );
    }
    final continuing =
        last == next.id && !_tracking.completed(item.id, next.id);
    final action = item.readable
        ? (continuing ? l.cbContinueReading : l.cbRead)
        : (continuing ? l.cbContinueWatching : l.cbPlay);
    final label =
        item.kind == ContentKind.movie || item.isDrama && next.number == 0
        ? action
        : [
            action,
            if (item.isDrama && next.season > 0 && catalog.seasons.length > 1)
              l.cbSeasonNumber(next.season),
            l.unitTitle(next, item.readable),
          ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppButton.primary(
          label: label,
          expand: true,
          icon: item.readable ? AppIcons.bookmark01 : AppIcons.play,
          onPressed: () => _open(next),
        ),
        if (!item.readable)
          AppButton.text(
            label: '${l.ntWatchTitle} · ${l.ahPremium}',
            icon: AppIcons.userGroup,
            onPressed: () => CallRooms.open(
              context,
              watchSeed: (contentId: item.id, unitId: next.id),
            ),
          ),
      ],
    );
  }
}

class _Related extends StatelessWidget {
  const _Related({required this.item, required this.similar, required this.repository});
  final ContentRepository repository;
  final ContentItem item;
  final List<ContentItem> similar;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final related = item.related
        .where((i) => !ContentTracking.instance.hidden(i.id) && i.id != item.id)
        .toList();
    final chronological = related
        .where(
          (e) => const {
            'prequel',
            'sequel',
            'collection',
            'franchise',
          }.contains(e.text('relation').toLowerCase()),
        )
        .toList();
    final order = chronological.toSet();
    return Column(
      children: [
        if (chronological.isNotEmpty)
          ContentShelf(
            repository: repository,
            title: l.cbOrder,
            items: [...chronological, item]
              ..sort((a, b) => a.year.compareTo(b.year)),
            scope: 'order',
          ),
        ContentShelf(
          repository: repository,
          title: l.cbRelated,
          items: related.where((i) => !order.contains(i)).toList(),
          scope: 'related',
        ),
        ContentShelf(
          repository: repository,
          title: l.cbSimilar,
          items: similar
              .where((i) => !ContentTracking.instance.hidden(i.id))
              .toList(),
          scope: 'similar',
        ),
      ],
    );
  }
}
