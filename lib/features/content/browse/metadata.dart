import 'package:intl/intl.dart';
import 'package:kumaanime/core/design_system/design_system.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import '../content.dart';
import 'cards.dart';
import 'catalog.dart';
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
      if (item.status.isNotEmpty) l.publication(item.status),
      if (item.duration > 0) l.cbMinutes(item.duration),
      if (item.chapterCount > 0) l.cbChapterCount(item.chapterCount),
      if (item.episodeCount > 0) l.cbEpisodeCount(item.episodeCount),
      if (release != null) DateFormat.yMMMd(l.localeName).format(release),
      if (item.text('latestChapter').isNotEmpty)
        l.cbLatestReport(item.text('latestChapter')),
      if (latest != null) DateFormat.yMMMd(l.localeName).format(latest),
      if (item.text('ageRating').isNotEmpty) item.text('ageRating'),
      if (item.text('demographic').isNotEmpty) item.text('demographic'),
    ];
    final languages = {
      if (item.language.isNotEmpty) item.language,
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
        if (item.synopsis.isNotEmpty) Synopsis(item.synopsis),
        for (final key in [
          'genre',
          'format',
          'country',
          'language',
          'collection',
          ...peopleFields,
        ])
          NovaMetadataSection(
            label: l.category(key),
            values: key == 'language'
                ? languages.toList()
                : facetValues(item, key),
            onSelect: (name) => onExplore(key, name),
          ),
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
          ('crew', l.cbCrew),
          ('directors', l.cbDirectors),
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
