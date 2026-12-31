import 'package:kumaanime/l10n/generated/app_localizations.dart';

import '../../avatar_decoration/models/decoration_model.dart';
import 'catalog_query.dart';

extension CatalogStrings on AppLocalizations {
  bool get _id => localeName == 'id';

  String categoryLabel(CatalogCategory category) => switch (category) {
    CatalogCategory.avatar => _id ? 'Dekorasi Avatar' : 'Avatar Decorations',
    CatalogCategory.effects => _id ? 'Efek Profil' : 'Profile Effects',
    CatalogCategory.nameplates => _id ? 'Papan Nama' : 'Nameplates',
    CatalogCategory.collection => _id ? 'Koleksi Saya' : 'My Collection',
    CatalogCategory.favorites => novaInboxFavorites,
  };

  String slotLabel(DecorationSlot slot) => switch (slot) {
    DecorationSlot.avatar => epAvatarStyle,
    DecorationSlot.effect => epProfileEffect,
    DecorationSlot.nameplate => epNameplate,
  };

  String sortLabel(CatalogSort sort) => switch (sort) {
    CatalogSort.catalog => _id ? 'Urutan katalog' : 'Catalog order',
    CatalogSort.newest => _id ? 'Koleksi terbaru' : 'Newest collections',
    CatalogSort.alphabetical => _id ? 'Koleksi A–Z' : 'Collections A–Z',
    CatalogSort.reverse => _id ? 'Koleksi Z–A' : 'Collections Z–A',
  };

  String get catalogSearch => _id ? 'Cari dekorasi' : 'Search decorations';
  String get catalogFilter => _id ? 'Filter koleksi' : 'Filter collection';
  String get catalogAccess => _id ? 'Akses dan status' : 'Access and status';
  String get searchCollections => _id ? 'Cari koleksi' : 'Search collections';
  String get catalogResults => _id ? 'Tampilkan hasil' : 'Show results';
  String get catalogClear => _id ? 'Tampilkan semua' : 'Show all';
  String get catalogExpand => _id ? 'Lihat semua' : 'See all';
  String get catalogCollapse => _id ? 'Ringkas' : 'Collapse';
  String get catalogNoMatches => _id
      ? 'Tidak ada dekorasi yang cocok.'
      : 'No matching decorations.';
  String emptyCatalog(CatalogCategory category) => switch (category) {
    CatalogCategory.favorites => _id
        ? 'Ketuk ikon hati pada dekorasi untuk menyimpannya di sini.'
        : 'Tap the heart on a decoration to save it here.',
    CatalogCategory.collection => _id
        ? 'Dekorasi yang kamu miliki akan muncul di sini.'
        : 'Decorations you own will appear here.',
    CatalogCategory.nameplates => _id
        ? 'Belum ada papan nama yang tersedia.'
        : 'No nameplates are available yet.',
    _ => _id
        ? 'Koleksi ini belum tersedia.'
        : 'This collection is not available yet.',
  };

  String get catalogOffline => _id
      ? 'Katalog offline. Menampilkan koleksi tersimpan.'
      : 'Offline. Showing saved collections.';
  String get catalogSignIn => _id
      ? 'Masuk untuk menerapkan dekorasi.'
      : 'Sign in to apply decorations.';
  String get catalogAccessFailed => _id
      ? 'Akses dekorasi gagal dimuat.'
      : 'Could not load decoration access.';
  String get catalogFavoriteFailed => _id
      ? 'Favorit gagal disimpan.'
      : 'Could not save your favorites.';
  String get resetCatalogBody => _id
      ? 'Lepas dekorasi avatar, efek profil, dan papan nama di semua perangkat.'
      : 'Remove your avatar decoration, profile effect and nameplate on all devices.';
  String get catalogReset => _id ? 'Dekorasi diatur ulang.' : 'Decorations reset.';
  String get catalogRemoveFailed => _id
      ? 'Dekorasi gagal dilepas.'
      : 'Could not remove the decoration.';
  String get catalogResetFailed => _id
      ? 'Gagal mengatur ulang dekorasi.'
      : 'Could not reset decorations.';
  String removeSlot(DecorationSlot slot) => switch (slot) {
    DecorationSlot.avatar => _id ? 'Lepas dekorasi avatar' : 'Remove avatar decoration',
    DecorationSlot.effect => _id ? 'Lepas efek profil' : 'Remove profile effect',
    DecorationSlot.nameplate => _id ? 'Lepas papan nama' : 'Remove nameplate',
  };
}
