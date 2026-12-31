import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import '../playback/policy.dart' show languageCode;
import 'cards.dart';
import 'catalog.dart';
import 'detail_loader.dart';
import 'discovery_labels.dart';
import 'presentation.dart';

class ProviderCredits extends StatelessWidget {
  const ProviderCredits({
    super.key,
    required this.item,
    required this.onProvider,
    this.alternatives = const [],
  });
  final ContentItem item;
  final ValueChanged<String> onProvider;
  final List<ContentData> alternatives;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final name = item.text('providerName');
    final label = name.isNotEmpty ? name : item.provider;
    final credit = item.text('credit');
    final additional = alternatives.where(
      (p) => p['id'] is String && p['id'] != item.id,
    );
    final sourceLabels = {
      for (final source in item.sources)
        if (source.label.isNotEmpty) source.label,
    };
    final licenseLinks = RegExp(r'https://[^\s)]+')
        .allMatches(item.license)
        .map((m) => m[0]!)
        .toSet();
    return NovaCard(
      padding: AppSpacing.cardInsets,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l.cbProvider(label),
                  style: context.appColors.typography.bodyStrong,
                ),
              ),
              if (item.url.isNotEmpty)
                AppIconButton(
                  icon: AppIcons.arrowUpRight01,
                  tooltip: l.cbSource,
                  onPressed: () => openSource(context, item.url),
                ),
            ],
          ),
          if (item.license.isNotEmpty)
            SelectableText(
              l.cbLicense(item.license),
              style: context.appColors.typography.bodySub,
            ),
          if (credit.isNotEmpty)
            Text(credit, style: context.appColors.typography.bodySub),
          for (final link in licenseLinks)
            TextButton(
              onPressed: () => openSource(context, link),
              child: Text(l.cbTerms),
            ),
          if (sourceLabels.isNotEmpty)
            Text(
              sourceLabels.join(' · '),
              style: context.appColors.typography.caption,
            ),
          if (additional.isNotEmpty) ...[
            BrowseHeading(l.cbOtherProviders),
            Wrap(
              spacing: AppSpacing.sm,
              children: [
                for (final row in additional)
                  FluentChip(
                    label: (row['providerName'] ?? row['provider'] ?? row['id'])
                        .toString(),
                    icon: row['playable'] == true
                        ? AppIcons.playCircle
                        : AppIcons.link01,
                    onTap: () => onProvider(row['id'] as String),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class Synopsis extends StatefulWidget {
  const Synopsis(this.text, {super.key});
  final String text;
  @override
  State<Synopsis> createState() => _SynopsisState();
}

class _SynopsisState extends State<Synopsis> {
  bool _expanded = false;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    return LayoutBuilder(
      builder: (context, box) {
        final style = context.appColors.typography.body;
        final painter = TextPainter(
          text: TextSpan(text: widget.text, style: style),
          maxLines: 4,
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
        )..layout(maxWidth: box.maxWidth);
        final overflow = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AppAnimatedSize(
              duration: AppAnimations.normal,
              alignment: Alignment.topCenter,
              child: Text(
                widget.text,
                style: style,
                maxLines: _expanded ? null : 4,
                overflow: _expanded
                    ? TextOverflow.visible
                    : TextOverflow.ellipsis,
              ),
            ),
            if (overflow)
              TextButton(
                onPressed: () => setState(() => _expanded = !_expanded),
                child: Text(_expanded ? l.cbLess : l.cbMore),
              ),
          ],
        );
      },
    );
  }
}

class DramaOverview extends StatelessWidget {
  const DramaOverview({
    super.key,
    required this.item,
    required this.episodes,
    required this.onRelease,
  });

  final ContentItem item;
  final List<ContentUnit> episodes;
  final VoidCallback onRelease;

  ContentUnit? _next(DateTime now) {
    ContentUnit? next;
    DateTime? earliest;
    void consider(ContentUnit unit) {
      final release = unit.release;
      if (release == null || !release.isAfter(now)) return;
      if (earliest == null || release.isBefore(earliest!)) {
        earliest = release;
        next = unit;
      }
    }

    for (final key in ['nextEpisode', 'scheduledEpisode']) {
      if (item.data[key] case final ContentData row) {
        consider(ContentUnit.fromMap(row));
      }
    }
    for (final unit in episodes) {
      consider(unit);
    }
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final colors = context.appColors;
    final next = _next(DateTime.now());
    final info = [
      if (item.status.isNotEmpty) l.publication(item.status),
      if (item.episodeCount > 0) l.cbEpisodeCount(item.episodeCount),
      if (item.duration > 0) l.cbMinutes(item.duration),
      if (item.subtitleLanguages.any((s) => languageCode(s) == 'id')) l.cbSub,
      ...item.genres.take(3),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpacing.sm,
        children: [
          if (info.isNotEmpty)
            Text(info.join(' · '), style: colors.typography.bodyStrong),
          if (next != null)
            Row(
              children: [
                AppIcon(AppIcons.clock01, color: colors.accent),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: ReleaseClock(
                    release: next.release!,
                    dateOnly: dayOnly(next),
                    label: [
                      l.nvAiring,
                      if (next.season > 0) l.cbSeasonNumber(next.season),
                      l.unitTitle(next, false),
                    ].join(' · '),
                    onRelease: onRelease,
                  ),
                ),
              ],
            ),
          if (item.synopsis.isNotEmpty) Synopsis(item.synopsis),
        ],
      ),
    );
  }
}

class _DramaCollections extends StatelessWidget {
  const _DramaCollections(this.item, this.onExplore);
  final ContentItem item;
  final void Function(String, String) onExplore;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final keys = <String, String>{
      for (final value in item.strings('collections'))
        (value == 'asian-drama' ? l.dramaTitle : l.dramaCategory(value)): value,
    };
    return NovaMetadataSection(
      label: l.cbCollections,
      values: keys.keys.toList(growable: false),
      onSelect: (label) => onExplore('collection', keys[label]!),
    );
  }
}

class DetailMetadata extends StatelessWidget {
  const DetailMetadata({
    super.key,
    required this.item,
    required this.onExplore,
  });
  final ContentItem item;
  final void Function(String, String) onExplore;
  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final release = item.date('releaseDate');
    final latest = item.date('latestChapterDate');
    final details = [
      if (!item.isDrama && item.status.isNotEmpty) l.publication(item.status),
      if (!item.isDrama && item.duration > 0) l.cbMinutes(item.duration),
      if (item.chapterCount > 0) l.cbChapterCount(item.chapterCount),
      if (!item.isDrama && item.episodeCount > 0)
        l.cbEpisodeCount(item.episodeCount),
      if (release != null) DateFormat.yMMMd(l.localeName).format(release),
      if (item.text('latestChapter').isNotEmpty)
        l.cbLatestReport(item.text('latestChapter')),
      if (latest != null) DateFormat.yMMMd(l.localeName).format(latest),
      if (item.text('ageRating').isNotEmpty) item.text('ageRating'),
      if (item.text('demographic').isNotEmpty) item.text('demographic'),
    ];
    final languages = {
      if (item.language.isNotEmpty && !item.silentEdition) item.language,
      ...item.strings('languages'),
    };
    final reviews = item.rows('reviews');
    final subtitles = {
      ...item.subtitleLanguages,
      for (final src in item.sources)
        for (final sub in src.subtitles)
          if (sub['language'] is String) sub['language'] as String,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (details.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
            child: Text(
              details.join(' · '),
              style: context.appColors.typography.bodySub,
            ),
          ),
        if (latest != null)
          Text(l.cbReportInfo, style: context.appColors.typography.caption),
        if (item.isDrama) ...[
          NovaMetadataSection(
            label: l.cbActors,
            values: item.cast,
            onSelect: (name) => onExplore('actor', name),
          ),
          NovaMetadataSection(
            label: l.cbDirectors,
            values: item.strings('directors'),
          ),
          NovaMetadataSection(label: l.cbCrew, values: item.strings('crew')),
        ] else if (item.synopsis.isNotEmpty)
          Synopsis(item.synopsis),
        for (final key in [
          'genre',
          'format',
          'country',
          'language',
          if (!item.isDrama) 'collection',
          for (final field in peopleFields)
            if (!item.isDrama || field != 'actor') field,
        ])
          NovaMetadataSection(
            label: l.category(key),
            values: key == 'language'
                ? languages.toList()
                : facetValues(item, key),
            onSelect: (name) => onExplore(
              key,
              item.isDrama &&
                      key == 'country' &&
                      item.text('countryCode').isNotEmpty
                  ? item.text('countryCode')
                  : name,
            ),
          ),
        if (item.isDrama) _DramaCollections(item, onExplore),
        NovaMetadataSection(label: l.cbAliases, values: item.aliases),
        NovaMetadataSection(
          label: l.cbVoices,
          values: [
            for (final role in item.rows('voiceActors'))
              if (role['actor'] != null && role['character'] != null)
                '${role['character']} · ${role['actor']}',
          ],
        ),
        if (item.text('ratingSource').isNotEmpty)
          NovaMetadataSection(
            label: l.cbRatingSource,
            values: [item.text('ratingSource')],
          ),
        if (item.text('publicationStatus').isNotEmpty)
          NovaMetadataSection(
            label: l.cbStatus,
            values: [item.text('publicationStatus')],
          ),
        NovaMetadataSection(label: l.cbSubtitles, values: subtitles.toList()),
        for (final (field, title) in [
          ('publications', l.cbPublications),
          ('networks', l.cbNetworks),
          if (!item.isDrama) ('crew', l.cbCrew),
          if (!item.isDrama) ('directors', l.cbDirectors),
          ('voiceActors', l.cbVoices),
          ('themes', l.cbThemes),
          ('openings', l.cbOpenings),
          ('endings', l.cbEndings),
        ])
          NovaMetadataSection(label: title, values: item.strings(field)),
        if (reviews.isNotEmpty) ...[
          BrowseHeading(l.cbReviews),
          for (final row in reviews.take(6))
            if ((row['text'] ?? row['content']) case final String body)
              NovaCard(
                padding: AppSpacing.cardInsets,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (row['author'] case final String author)
                      Text(
                        author,
                        style: context.appColors.typography.bodyStrong,
                      ),
                    Synopsis(body),
                  ],
                ),
              ),
        ],
      ],
    );
  }
}
