import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/admin.dart';
import '../content.dart';
import '../playback/policy.dart' show playableEpisode;
import '../tracking/tracking.dart';
import 'cards.dart';
import 'catalog.dart';
import 'detail_loader.dart';
import 'presentation.dart';

class UnitCatalog extends ChangeNotifier {
  UnitCatalog(this.item, this.repository) {
    for (final row in item.rows('seasons')) {
      final number = row['number'];
      if (number is int) _seasons.add(number);
    }
    _append(item.units);
    final count = item.readable ? item.chapterCount : item.episodeCount;
    if (_units.isNotEmpty &&
        item.data['moreUnits'] != true &&
        count <= _units.length)
      nextPage = null;
  }
  final ContentItem item;
  final ContentRepository repository;
  final _units = <String, ContentUnit>{};
  final _seasons = <int>{};
  List<int> get seasons => _seasons.toList()..sort();
  List<ContentUnit> all = const [], ordered = const [], visible = const [];
  List<ContentUnit> episodes = const [];
  int? get serverSeason => _remoteSeasons ? season : null;
  bool loading = false, failed = false, descending = false;
  int? nextPage = 1, season;
  String search = '';
  late final bool _remoteSeasons =
      !item.readable && item.units.isEmpty && item.rows('seasons').isNotEmpty;
  Completer<void>? _request;
  void _append(List<ContentUnit> units) {
    for (final unit in units) {
      _units[unit.id] = unit;
      if (unit.season > 0 || !item.readable && unit.data['season'] == 0) {
        _seasons.add(unit.season);
      }
    }
    all = _units.values.toList(growable: false);
    ordered = selectUnits(all);
    if (!item.readable) {
      episodes = ordered
          .where((unit) => playableEpisode(item, unit))
          .toList(growable: false);
    }
    _filter();
  }

  void _filter() {
    visible = season == null && search.isEmpty && !descending
        ? ordered
        : selectUnits(
            ordered,
            season: season,
            search: search,
            descending: descending,
          );
  }

  void change({int? selected, String? term, bool? reverse}) {
    if (term != null) {
      search = term;
    } else if (reverse != null) {
      descending = reverse;
    } else {
      if (season == selected) return;
      _seasonRevision++;
      season = selected;
      if (_remoteSeasons) {
        _request?.complete();
        _request = null;
        loading = false;
        nextPage = 1;
        _units.clear();
        _append(const []);
        unawaited(load());
        return;
      }
    }
    _filter();
    notifyListeners();
  }

  /// Don't restart at episode one while a saved episode or its successor
  /// is still on a later page. A season selection deliberately scopes play.
  bool needsResumePage(String last, bool Function(String) completed) {
    if (item.readable || last.isEmpty || nextPage == null || season != null) {
      return false;
    }
    final index = episodes.indexWhere((unit) => unit.id == last);
    if (index < 0) return !_units.containsKey(last);
    for (var i = index; i < episodes.length; i++) {
      if (!completed(episodes[i].id)) return false;
    }
    return true;
  }

  Future<void> loadForResume(
    String last,
    bool Function(String) completed,
  ) async {
    if (loading) return;
    final epoch = _seasonRevision;
    while (epoch == _seasonRevision && needsResumePage(last, completed)) {
      await load();
      if (failed) break;
    }
  }

  int _seasonRevision = 0;

  Future<void> load() async {
    if (loading || nextPage == null) return;
    final signal = _request = Completer<void>();
    loading = true;
    failed = false;
    notifyListeners();
    try {
      final result = await repository.units(
        item.id,
        page: nextPage!,
        season: serverSeason,
        abortTrigger: signal.future,
      );
      if (signal.isCompleted) return;
      _append(result.items);
      nextPage = result.more && nextPage! < 10000 ? nextPage! + 1 : null;
    } on ContentFailure {
      if (!signal.isCompleted) failed = true;
    } finally {
      if (!signal.isCompleted) {
        loading = false;
        _request = null;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _seasonRevision++;
    _request?.complete();
    super.dispose();
  }
}

class UnitControls extends StatelessWidget {
  const UnitControls({super.key, required this.catalog});
  final UnitCatalog catalog;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final reading = catalog.item.readable;
    final seasons = catalog.seasons;
    final sort = AppIconButton(
      icon: catalog.descending ? AppIcons.sortByUp01 : AppIcons.sortByDown01,
      tooltip: catalog.descending ? l.cbFirst : l.cbLast,
      onPressed: () => catalog.change(reverse: !catalog.descending),
    );
    final strip = seasons.length > 1
        ? BrowseStrip(
            children: [
              FluentChip(
                label: l.cbAll,
                selected: catalog.season == null,
                onTap: () => catalog.change(),
              ),
              for (final season in seasons)
                FluentChip(
                  label: season == 0 ? l.cbSpecial : l.cbSeasonNumber(season),
                  selected: catalog.season == season,
                  onTap: () => catalog.change(selected: season),
                ),
            ],
          )
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!catalog.item.isDrama) ...[
          BrowseHeading(reading ? l.cbChapters : l.cbEpisodes, trailing: sort),
          ?strip,
        ] else if (strip != null || catalog.all.length > 1)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.sm),
            child: Row(
              children: [
                Expanded(
                  child:
                      strip ??
                      Text(
                        catalog.descending ? l.cbLast : l.cbFirst,
                        style: context.appColors.typography.bodySub,
                      ),
                ),
                sort,
              ],
            ),
          ),
        if (reading ||
            catalog.search.isNotEmpty ||
            catalog.all.length > 5 ||
            catalog.nextPage != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: AppSearchField(
              hint: reading ? l.cbFindChapter : l.cbFindEpisode,
              margin: EdgeInsets.zero,
              onChanged: (term) => catalog.change(term: term),
              onSubmitted: (term) => catalog.change(term: term),
            ),
          ),
        if (catalog.visible.isEmpty && !catalog.loading && !catalog.failed)
          Text(
            catalog.nextPage != null
                ? l.cbNotLoaded
                : catalog.item.isDrama && catalog.search.isEmpty
                ? l.wsNoEpisodesFound
                : l.cbNoUnits,
            style: context.appColors.typography.bodySub,
          ),
      ],
    );
  }
}

class NovaEpisodeTile extends StatelessWidget {
  const NovaEpisodeTile({
    super.key,
    required this.item,
    required this.unit,
    required this.onTap,
    this.onRelease,
  });
  final ContentItem item;
  final ContentUnit unit;
  final VoidCallback? onTap, onRelease;
  bool get reading => false;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final tracking = ContentTracking.instance;
    final done = tracking.completed(item.id, unit.id);
    final position = tracking.position(item.id, unit.id);
    final title = reading && unitOrdinal(unit) != unit.number
        ? l.cbExtraChapter(unitOrdinal(unit).toString())
        : l.unitTitle(unit, reading);
    final release = unit.release;
    final future = release != null && release.isAfter(DateTime.now());
    final playable = reading
        ? playableUnit(item, unit)
        : playableEpisode(item, unit);
    final total = position > 0 && !done && !reading
        ? tracking.total(item.id, unit.id)
        : 0;
    final description = [
      if (unit.season > 0) l.cbSeasonNumber(unit.season),
      if (!reading && unit.data['season'] == 0) l.cbSpecial,
      if (unit.duration > 0) l.cbMinutes(unit.duration),
      if (unit.filler) l.cbFiller,
      if (unit.language.isNotEmpty) unit.language,
      if (done)
        reading ? l.cbReadDone : l.cbWatched
      else if (position > 0)
        reading
            ? l.cbPage(position)
            : l.cbMinutes(Duration(milliseconds: position).inMinutes)
      else if (reading && playable)
        l.cbUnread,
      if (item.isDrama && !future && !playable)
        unit.url.isEmpty ? l.plUnavailable : l.cbSource,
    ];
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: NovaCard(
        variant: NovaCardVariant.media,
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpacing.sm,
          AppSpacing.sm,
          0,
          AppSpacing.sm,
        ),
        onTap: future ? null : onTap,
        child: Row(
          children: [
            if (unit.thumbnail.isNotEmpty &&
                MediaQuery.sizeOf(context).width >= 350) ...[
              FluentPoster(
                url: unit.thumbnail,
                width: reading ? 44 : 80,
                height: reading ? 64 : 54,
                radius: AppRadius.sm,
              ),
              const SizedBox(width: AppSpacing.sm),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    [
                      title,
                      if (unit.title.isNotEmpty &&
                          unit.title != title &&
                          unit.title != unitOrdinal(unit).toString())
                        unit.title,
                    ].join(' · '),
                    style: colors.typography.bodyStrong,
                  ),
                  if (unit.synopsis.isNotEmpty)
                    Text(
                      unit.synopsis,
                      style: colors.typography.bodySub,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                    ),
                  if (description.isNotEmpty)
                    Text(
                      description.join(' · '),
                      style: colors.typography.caption,
                    ),
                  if (total > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: LinearProgressIndicator(
                        value: (position / total).clamp(0.0, 1.0),
                        semanticsLabel: l.cbContinueWatching,
                      ),
                    ),
                  if (release != null)
                    if (future)
                      ReleaseClock(
                        release: release,
                        dateOnly: dayOnly(unit),
                        onRelease: onRelease,
                      )
                    else
                      Text(
                        MaterialLocalizations.of(context)
                            .formatMediumDate(release.toLocal()),
                        style: colors.typography.caption,
                      ),
                ],
              ),
            ),
            if (future || onTap != null)
              AppIcon(
                future
                    ? AppIcons.clock01
                    : done
                    ? AppIcons.checkmarkCircle01
                    : !playable
                    ? AppIcons.arrowUpRight01
                    : reading
                    ? AppIcons.bookmark01
                    : AppIcons.playCircle,
                color: done ? colors.success : colors.accent,
                semanticLabel: future
                    ? l.cbUpcoming
                    : !playable
                    ? l.cbSource
                    : reading
                    ? l.cbRead
                    : l.cbPlay,
              ),
            AppIconButton(
              icon: AppIcons.flag02,
              tooltip: l.cbReport,
              onPressed: () => reportContent(context, item, unit: unit),
            ),
          ],
        ),
      ),
    );
  }
}

class NovaChapterTile extends NovaEpisodeTile {
  const NovaChapterTile({
    super.key,
    required super.item,
    required super.unit,
    required super.onTap,
    super.onRelease,
  });
  @override
  bool get reading => true;
}
