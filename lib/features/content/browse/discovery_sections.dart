import 'package:kumaanime/core/ui/ui.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:material_ui/material_ui.dart';

import 'categories.dart';
import 'discovery_labels.dart';
import 'presentation.dart';

enum DiscoveryScope { catalog, comics, drama }

class DiscoverySections extends StatelessWidget {
  const DiscoverySections({
    super.key,
    required this.scope,
    required this.selected,
    required this.sort,
    required this.onSection,
    required this.onSort,
    required this.personalized,
  });

  final DiscoveryScope scope;
  final String selected, sort;
  final ValueChanged<String> onSection, onSort;
  final bool personalized;

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context);
    final drama = scope == DiscoveryScope.drama;
    final sections = drama
        ? const [
            'asian-drama',
            'KR',
            'CN',
            'JP',
            'TH',
            'ID',
            'TW',
            'short-drama',
            'variety-show',
          ]
        : const ['manga', 'manhwa', 'manhua', 'indonesian', 'ID', 'comic'];
    final label = drama ? l.dramaCategory : l.comicCategory;
    final orders = [
      'popular',
      if (drama) ...[
        'trending',
        'latest',
        'ongoing',
        'schedule',
        'upcoming',
      ] else ...[
        if (!const {'ID', 'comic', 'indonesian'}.contains(selected)) 'trending',
        'chapters',
        if (!const {'ID', 'comic', 'indonesian'}.contains(selected)) 'weekly',
      ],
      'completed',
      if (personalized) 'recommended',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: BrowseStrip(
                children: [
                  for (final value in sections)
                    CatalogChoice(
                      key: ValueKey(value),
                      label: label(value),
                      selected: value == selected,
                      onTap: () => onSection(value),
                    ),
                ],
              ),
            ),
            AppIconButton(
              icon: AppIcons.grid,
              tooltip: l.cbCategories,
              onPressed: () async {
                final value = await AppBottomSheet.choose<String>(
                  context,
                  title: l.cbCategories,
                  selected: selected,
                  choices: {for (final key in sections) key: label(key)},
                );
                if (context.mounted && value != null) onSection(value);
              },
            ),
          ],
        ),
        BrowseStrip(
          children: [
            for (final value in orders)
              TextButton(
                onPressed: () => onSort(value),
                style: TextButton.styleFrom(
                  foregroundColor: value == sort
                      ? context.appColors.accent
                      : context.appColors.textSub,
                ),
                child: Semantics(
                  selected: value == sort,
                  child: Text(
                    drama && value == 'trending' ? l.sortTrending : l.ordering(value, reading: !drama),
                    style: value == sort
                        ? const TextStyle(
                            fontWeight: FontWeight.bold,
                            decoration: TextDecoration.underline,
                          )
                        : null,
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
