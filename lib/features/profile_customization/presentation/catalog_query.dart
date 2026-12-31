import 'package:collection/collection.dart' show mergeSort;

import '../../avatar_decoration/models/decoration_model.dart';
import '../../avatar_decoration/models/decoration_product.dart';
import '../../cosmetics/controllers/decoration_controller.dart';

enum CatalogCategory {
  avatar(DecorationSlot.avatar),
  effects(DecorationSlot.effect),
  nameplates(DecorationSlot.nameplate),
  collection(null, DecorationFilter.owned),
  favorites(null, DecorationFilter.favorites);

  const CatalogCategory(this.slot, [this.scope = DecorationFilter.all]);
  final DecorationSlot? slot;
  final DecorationFilter scope;

  static CatalogCategory forSlot(DecorationSlot slot) => switch (slot) {
    DecorationSlot.avatar => avatar,
    DecorationSlot.effect => effects,
    DecorationSlot.nameplate => nameplates,
  };
}

enum CatalogSort { catalog, newest, alphabetical, reverse }

// Source effect and nameplate IDs are Discord snowflakes. Avatars use
// opaque asset hashes and inherit their collection date when available.
int _releaseDate(DecorationProduct product) {
  final date = product.remote?.releasedAt ?? 0;
  if (date != 0 || product.slot == DecorationSlot.avatar) return date;
  final id = int.tryParse(product.id.substring(product.id.indexOf('_') + 1));
  if (id == null || id < 1 << 50) return 0;
  return (id >> 22) + 1420070400000;
}

typedef CatalogFilters = ({
  DecorationFilter access,
  DecorationSlot? slot,
  String? collection,
});

const CatalogFilters noCatalogFilters = (
  access: DecorationFilter.all,
  slot: null,
  collection: null,
);

/// A collection can contain multiple kinds of products. Keep a separate row
/// for each slot so selections and aspect ratios never bleed across slots.
List<List<DecorationProduct>> catalogGroups({
  required DecorationController controller,
  required CatalogCategory category,
  required CatalogFilters filters,
  required CatalogSort sort,
  required String query,
  required String Function(DecorationSlot) selection,
}) {
  final only = category.slot ?? filters.slot;
  final scope = category.scope;
  final intersect = scope != DecorationFilter.all && filters.access != DecorationFilter.all;
  final groups = <List<DecorationProduct>>[];
  for (final slot in DecorationSlot.values) {
    if (only != null && slot != only) continue;
    final selected = selection(slot);
    final rows = controller.groupsFor(
      slot,
      filter: scope == DecorationFilter.all ? filters.access : scope,
      draftId: selected,
      collection: filters.collection,
      query: query,
    );
    if (!intersect) {
      if (only != null && sort == CatalogSort.catalog) return rows;
      groups.addAll(rows);
      continue;
    }
    for (final row in rows) {
      final matches = row.where((item) => controller
          .status(item, draftId: selected)
          .matches(filters.access)).toList(growable: false);
      if (matches.isNotEmpty) groups.add(matches);
    }
  }
  if (groups.length < 2 || sort == CatalogSort.catalog) return groups;

  // A matching product may be older than its collection's latest release.
  // Compute the key once using the whole collection, even under a search.
  if (sort == CatalogSort.newest) {
    final releases = <String, int>{};
    for (final item in controller.items) {
      final date = _releaseDate(item);
      if (date > (releases[item.collectionTitle] ?? 0)) {
        releases[item.collectionTitle] = date;
      }
    }
    if (releases.isNotEmpty) {
      mergeSort(groups, compare: (a, b) =>
          (releases[b.first.collectionTitle] ?? 0)
              .compareTo(releases[a.first.collectionTitle] ?? 0));
    }
  } else {
    final direction = sort == CatalogSort.alphabetical ? 1 : -1;
    mergeSort(groups, compare: (a, b) => direction * a.first.collectionTitle
        .toLowerCase().compareTo(b.first.collectionTitle.toLowerCase()));
  }
  return groups;
}
