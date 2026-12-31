import 'package:intl/intl.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import '../tracking/tracking.dart';
import 'cards.dart';
import 'catalog.dart';
import 'detail.dart';
import 'discovery_sections.dart';
import 'presentation.dart';

void showContent(
  BuildContext context,
  ContentItem item,
  Object tag, {
  ContentRepository? repository,
}) => openBrowsePage(
  context,
  NovaContentDetailPage(
    id: item.id,
    initial: item,
    heroTag: tag,
    repository: repository,
  ),
);

class ContentShelf extends StatelessWidget {
  const ContentShelf({
    super.key,
    required this.title,
    required this.items,
    required this.scope,
    this.progress = false,
    this.repository,
  });
  final ContentRepository? repository;
  final String title, scope;
  final List<ContentItem> items;
  final bool progress;
  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    final l = AppLocalizations.of(context);
    final scaled = MediaQuery.textScalerOf(context).scale(14);
    final width = progress
        ? (MediaQuery.sizeOf(context).width * .72).clamp(210.0, 310.0)
        : 124.0 * catalogScale;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        BrowseHeading(title),
        SizedBox(
          height: progress
              ? 110 + 3 * (scaled - 14).clamp(0.0, double.infinity)
              : width * 1.5 + posterCaptionHeight(context),
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.sm),
            itemBuilder: (context, index) {
              final item = items[index];
              final tag = (scope, item.id, index);
              void open() =>
                  showContent(context, item, tag, repository: repository);
              if (!progress)
                return SizedBox(
                  width: width,
                  child: catalogCard(item, tag, open),
                );
              final tracking = ContentTracking.instance;
              final last = tracking.lastUnit(item.id);
              final current = item.units.where((e) => e.id == last).firstOrNull;
              final position = tracking.position(item.id, last);
              final total = tracking.total(item.id, last);
              final subtitle = [
                if (current != null)
                  l.unitTitle(current, item.readable)
                else
                  l.category(item.kind.name),
                if (position > 0)
                  item.readable
                      ? l.cbPage(position)
                      : l.cbMinutes(Duration(milliseconds: position).inMinutes),
              ].join(' · ');
              return SizedBox(
                width: width,
                child: NovaProgressCard(
                  item: item,
                  onTap: open,
                  heroTag: tag,
                  subtitle: subtitle,
                  progress: total > 0
                      ? (position / total).clamp(0.0, 1.0)
                      : null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class DiscoveryShelves extends StatelessWidget {
  const DiscoveryShelves({
    super.key,
    required this.items,
    required this.kind,
    required this.scope,
    this.repository,
  });
  final ContentRepository? repository;
  final DiscoveryScope scope;
  final List<ContentItem> items;
  final String kind;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final tracking = ContentTracking.instance;
    bool matches(ContentItem item) =>
        !tracking.hidden(item.id) &&
        switch (scope) {
          DiscoveryScope.catalog => kind == 'all' || item.kind.name == kind,
          DiscoveryScope.comics =>
            item.readable && item.kind != ContentKind.novel,
          DiscoveryScope.drama =>
            item.kind == ContentKind.series &&
                item.strings('collections').contains('asian-drama'),
        };
    final continuing = tracking.continuing.where(matches);
    final seeds = tracking.because.where(matches);
    final seed = seeds.firstOrNull;
    return Column(
      children: [
        for (final reading in [false, true])
          ContentShelf(
            repository: repository,
            title: reading ? l.cbContinueReading : l.cbContinueWatching,
            scope: reading ? 'reading' : 'watching',
            items: continuing
                .where((i) => i.readable == reading)
                .take(12)
                .toList(),
            progress: true,
          ),
        if (tracking.enabled &&
            ContentKind.values.any((k) => k.readable && k.name == kind))
          ContentShelf(
            repository: repository,
            title: l.cbHistoryReading,
            items: tracking.history.where(matches).take(10).toList(),
            scope: 'history',
          ),
        if (seed != null && tracking.personalized)
          ContentShelf(
            repository: repository,
            title: seed.readable
                ? l.cbBecauseRead(seed.title)
                : l.cbBecauseWatched(seed.title),
            scope: 'similar',
            items: tracking
                .similar(seed, items)
                .where((i) => i.id != seed.id)
                .take(8)
                .toList(),
          ),
        if (tracking.personalized &&
            seed == null &&
            tracking.library.isNotEmpty)
          ContentShelf(
            repository: repository,
            title: l.cbRecommended,
            scope: 'recommended',
            items: tracking.recommend(items).take(8).toList(),
          ),
      ],
    );
  }
}

class WeekCalendar extends StatelessWidget {
  const WeekCalendar({
    super.key,
    required this.items,
    required this.day,
    required this.select,
    required this.loading,
    this.repository,
  });
  final ContentRepository? repository;
  final List<ContentItem> items;
  final DateTime day;
  final bool loading;
  final ValueChanged<DateTime> select;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final now = DateTime.now();
    final days = List.generate(
      7,
      (i) => DateTime(now.year, now.month, now.day + i),
    );
    final entries = [
      for (final item in items)
        if (upcoming(item) case final unit?
            when DateUtils.isSameDay(unit.release?.toLocal(), day))
          (item, unit),
    ];
    entries.sort((a, b) => a.$2.release!.compareTo(b.$2.release!));
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              BrowseHeading(l.cbZone(now.timeZoneName)),
              BrowseStrip(
                children: [
                  for (final date in days)
                    FluentChip(
                      label: DateFormat.MMMEd(l.localeName).format(date),
                      selected: DateUtils.isSameDay(date, day),
                      onTap: () => select(date),
                    ),
                ],
              ),
              if (entries.isEmpty && !loading)
                Padding(
                  padding: AppSpacing.cardInsets,
                  child: Text(l.cbNoSchedule),
                ),
            ],
          ),
        ),
        SliverList.builder(
          itemCount: entries.length,
          itemBuilder: (context, index) {
            final (item, unit) = entries[index];
            return ListTile(
              contentPadding: EdgeInsets.zero,
              leading: FluentPoster(
                url: item.poster,
                width: 38,
                height: 54,
                radius: AppRadius.sm,
              ),
              title: Text(item.title),
              subtitle: ReleaseClock(
                release: unit.release!,
                dateOnly: dayOnly(unit),
                label: l.unitTitle(unit, false),
              ),
              onTap: () => showContent(context, item, (
                'calendar',
                item.id,
              ), repository: repository),
            );
          },
        ),
      ],
    );
  }
}
