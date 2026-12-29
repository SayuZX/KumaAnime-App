import '../../avatar_decoration/models/decoration_product.dart';
import '../models/cosmetic_item.dart';
import '../../avatar_decoration/services/decoration_cache.dart';

/// The manifest owns WebP timing and identity. Merchandising never changes an
/// entitlement ID, even when a preset moves to a different collection.
class DecorationRepository {
  List<DecorationProduct>? _catalog;

  Future<List<DecorationProduct>> catalog() async {
    if (_catalog != null) return _catalog!;
    final avatars = await DecorationCache.instance.load();
    return _catalog = List.unmodifiable([
      for (final item in avatars.values)
        DecorationProduct(
          item.id,
          item.title,
          switch (item.id) {
            'wraith' || 'ghost' || 'twinkle' => DecorationCollection.fantasy,
            'headset' || 'bats' || 'rays' => DecorationCollection.neon,
            _ => DecorationCollection.values.byName(
              item.collection.toLowerCase(),
            ),
          },
          item.description,
          item.descriptionEn,
        ),
    ]);
  }

  List<DecorationProduct> merge(
    List<DecorationProduct> builtIn,
    Map<String, CosmeticItem> remote,
  ) {
    if (remote.isEmpty) return builtIn;
    final localIds = builtIn.map((item) => item.id).toSet();
    return List.unmodifiable([
      ...builtIn,
      for (final item in remote.values)
        if (!localIds.contains(item.id))
          DecorationProduct(
            item.id,
            item.title,
            DecorationCollection.galaxy,
            item.collection,
            item.collection,
            remote: item,
          ),
    ]);
  }
}
