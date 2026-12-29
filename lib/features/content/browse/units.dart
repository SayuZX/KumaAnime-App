import 'dart:async';

import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../admin/admin.dart';
import '../content.dart';
import '../tracking/tracking.dart';
import 'cards.dart';
import 'catalog.dart';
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
  bool loading = false, failed = false, descending = false;
  int? nextPage = 1, season;
  String search = '';
  late final bool _remoteSeasons =
      !item.readable && item.units.isEmpty && item.rows('seasons').isNotEmpty;
  Completer<void>? _request;
  void _append(List<ContentUnit> units) {
    for (final unit in units) {
      _units[unit.id] = unit;
      if (unit.season > 0) _seasons.add(unit.season);
    }
    all = _units.values.toList(growable: false);
    ordered = selectUnits(all);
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
        season: _remoteSeasons ? season : null,
        abortTrigger: signal.future,
      );
      if (signal.isCompleted) return;
      _append(result.items);
      nextPage = result.more ? nextPage! + 1 : null;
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BrowseHeading(
          reading ? l.cbChapters : l.cbEpisodes,
          trailing: AppIconButton(
            icon: catalog.descending
                ? AppIcons.sortByUp01
                : AppIcons.sortByDown01,
            tooltip: catalog.descending ? l.cbFirst : l.cbLast,
            onPressed: () => catalog.change(reverse: !catalog.descending),
          ),
        ),
        if (seasons.length > 1)
          BrowseStrip(
            children: [
              FluentChip(
                label: l.cbAll,
                selected: catalog.season == null,
                onTap: () => catalog.change(),
              ),
              for (final season in seasons)
                FluentChip(
                  label: l.cbSeasonNumber(season),
                  selected: catalog.season == season,
                  onTap: () => catalog.change(selected: season),
                ),
            ],
          ),
        if (reading || catalog.all.length > 5 || catalog.nextPage != null)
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
            catalog.nextPage == null ? l.cbNoUnits : l.cbNotLoaded,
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
    final playable = playableUnit(item, unit);
    final description = [
      if (unit.season > 0) l.cbSeasonNumber(unit.season),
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
