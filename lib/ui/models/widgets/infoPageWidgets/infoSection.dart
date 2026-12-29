import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/ui/models/providers/infoProvider.dart';
import 'package:kumaanime/ui/models/widgets/infoPageWidgets/scrollingList.dart';

class InfoSection extends StatefulWidget {
  final Size size;
  final InfoProvider provider;
  final int splitWidth;
  const InfoSection({super.key, required this.provider, required this.size, required this.splitWidth});

  @override
  State<InfoSection> createState() => _InfoSectionState();
}

class _InfoSectionState extends State<InfoSection> {
  final _recommendations = ScrollController();
  final _characters = ScrollController();
  final _related = ScrollController();

  @override
  void dispose() {
    _recommendations.dispose();
    _characters.dispose();
    _related.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.appColors;
    final loc = AppLocalizations.of(context);
    final data = widget.provider.data;
    final splitWidth = widget.splitWidth;
    final facts = [
      (loc.isecStatus, data.status?.replaceAll('_', ' ')),
      (loc.isecDuration, data.duration),
      (loc.isecStudios, data.studios.whereType<String>().join(', ')),
      (loc.isecAirStart, data.aired['start']),
      (loc.isecAirEnd, data.aired['end']),
    ];
    final summary = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(loc.isecSynopsis, style: palette.typography.subtitle),
      const SizedBox(height: 8),
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 780),
        child: SelectableText(data.synopsis?.trim().isNotEmpty == true ? data.synopsis! : loc.isecNoSynopsis,
            style: palette.typography.body.copyWith(height: 1.6)),
      ),
      if (data.genres.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(loc.isecGenres, style: palette.typography.subtitle),
        const SizedBox(height: 8),
        Text(data.genres.join('  ·  '), style: palette.typography.bodySub),
      ],
      if (data.tags?.isNotEmpty ?? false) ...[
        const SizedBox(height: 16),
        Text(loc.isecTags, style: palette.typography.subtitle),
        const SizedBox(height: 8),
        Text(data.tags!.join('  ·  '), style: palette.typography.bodySub),
      ],
    ]);
    final details = AppSurface(
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final (name, value) in facts)
          if (value != null && value.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Expanded(flex: 2, child: Text(name, style: palette.typography.bodySub)),
                const SizedBox(width: 12),
                Expanded(flex: 3, child: Text(value, style: palette.typography.bodyStrong, textAlign: TextAlign.end)),
              ]),
            ),
      ]),
    );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (widget.size.width >= splitWidth)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: summary),
          const SizedBox(width: 32),
          SizedBox(width: 360, child: details),
        ])
      else ...[
        summary,
        const SizedBox(height: 24),
        details,
      ],
      if (data.characters.isNotEmpty)
        ScrollingList.character(context, splitWidth, _characters, data.characters),
      if (data.related.isNotEmpty)
        ScrollingList.animeCards(context, splitWidth, _related, loc.imRelated, data.related),
      if (data.recommended.isNotEmpty)
        ScrollingList.animeCards(context, splitWidth, _recommendations, loc.isecRecommended, data.recommended),
    ]);
  }
}
