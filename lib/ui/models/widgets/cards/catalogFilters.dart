import 'package:material_ui/material_ui.dart';
import 'package:kumaanime/core/commons/genresAndTags.dart' as gt;
import 'package:kumaanime/core/database/anilist/types.dart';
import 'package:kumaanime/l10n/generated/app_localizations.dart';
import 'package:kumaanime/core/ui/ui.dart';

class CatalogFilters {
  final List<String> genres;
  final List<String> tags;
  final RangeValues rating;
  final AnilistSortType sort;

  const CatalogFilters({
    this.genres = const [],
    this.tags = const [],
    this.rating = const RangeValues(1, 10),
    this.sort = AnilistSortType.trendingDesc,
  });

  int get count => genres.length + tags.length;

  Future<CatalogFilters?> edit(BuildContext context, String Function(AnilistSortType) sortLabel) {
    final loc = AppLocalizations.of(context);
    final nextGenres = genres.toSet();
    final nextTags = tags.toSet();
    var nextSort = sort;
    var range = rating;
    var query = '';
    return AppBottomSheet.show<CatalogFilters>(
      context,
      title: loc.genresFilters,
      child: StatefulBuilder(builder: (ctx, update) {
        Widget options(Iterable<String> values, Set<String> selected) => Wrap(
          spacing: 8, runSpacing: 8,
          children: [
            for (final value in values)
              FluentChip(
                label: value,
                selected: selected.contains(value),
                onTap: () => update(() {
                  if (!selected.remove(value)) selected.add(value);
                }),
              ),
          ],
        );
        final matching = query.isEmpty
            ? gt.tags
            : gt.tags.where((tag) => tag.toLowerCase().contains(query)).toList(growable: false);
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(loc.subIndoGenres, style: AppTypography.subtitle),
          const SizedBox(height: 12),
          options(gt.genres, nextGenres),
          const SizedBox(height: 24),
          Text(loc.genresTagsTitle, style: AppTypography.subtitle),
          const SizedBox(height: 12),
          AppSearchField(
            hint: loc.searchHint,
            margin: EdgeInsets.zero,
            debounce: Duration.zero,
            onChanged: (value) => update(() => query = value.toLowerCase().trim()),
          ),
          const SizedBox(height: 12),
          if (matching.isEmpty)
            Text(loc.stateNoResultsTitle, style: AppTypography.bodySub)
          else
            SizedBox(
              height: (MediaQuery.sizeOf(ctx).height * .32).clamp(160.0, 280.0),
              child: GridView.builder(
                key: ValueKey(query),
                primary: false,
                padding: EdgeInsets.zero,
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 240,
                  mainAxisExtent: 24 + MediaQuery.textScalerOf(ctx).scale(13) * 2.6,
                  crossAxisSpacing: 8,
                  mainAxisSpacing: 8,
                ),
                itemCount: matching.length,
                itemBuilder: (context, index) {
                  final tag = matching[index];
                  final selected = nextTags.contains(tag);
                  return Semantics(
                    selected: selected,
                    button: true,
                    child: Material(
                      color: selected ? AppTokens.accent : AppTokens.layer,
                      borderRadius: BorderRadius.circular(AppRadius.md),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(AppRadius.md),
                        onTap: () => update(() {
                          if (!nextTags.remove(tag)) nextTags.add(tag);
                        }),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Center(child: Text(tag,
                            maxLines: 2, textAlign: TextAlign.center, overflow: TextOverflow.ellipsis,
                            style: AppTypography.caption.copyWith(color: selected ? AppTokens.onAccent : AppTokens.text),
                          )),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          const SizedBox(height: 24),
          Text('${loc.genresRatingRange}: ${range.start.toInt()} – ${range.end.toInt()}', style: AppTypography.subtitle),
          RangeSlider(
            values: range, min: 1, max: 10, divisions: 9,
            labels: RangeLabels('${range.start.toInt()}', '${range.end.toInt()}'),
            activeColor: AppTokens.accent,
            onChanged: (v) => update(() => range = v),
          ),
          const SizedBox(height: 12),
          Text(loc.genresSortTitle, style: AppTypography.subtitle),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final value in AnilistSortType.values)
              FluentChip(
                label: sortLabel(value), selected: value == nextSort,
                onTap: () => update(() => nextSort = value),
              ),
          ]),
          const SizedBox(height: 24),
          Row(children: [
            Expanded(child: AppButton.secondary(label: loc.genresCancel, onPressed: () => Navigator.pop(ctx))),
            const SizedBox(width: 12),
            Expanded(child: AppButton.primary(
              label: loc.genresApply,
              onPressed: () => Navigator.pop(ctx, CatalogFilters(
                genres: nextGenres.toList(), tags: nextTags.toList(), rating: range, sort: nextSort,
              )),
            )),
          ]),
        ]);
      }),
    );
  }
}
