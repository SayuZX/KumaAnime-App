import 'package:flutter/foundation.dart';

import '../../cosmetics/models/cosmetic_item.dart';
import 'decoration_model.dart';

enum DecorationCollection {
  galaxy('Galaxy'),
  anime('Anime'),
  fantasy('Fantasy'),
  neon('Neon');

  const DecorationCollection(this.title);
  final String title;
  String get artwork => 'assets/decorations/banners/$name.webp';
}

enum DecorationFilter {
  all('All', 'Semua'),
  owned('Owned', 'Dimiliki'),
  favorites('Favorites', 'Favorit'),
  free('Free', 'Gratis'),
  premium('Premium', 'Premium'),
  exclusive('Exclusive', 'Eksklusif'),
  locked('Locked', 'Terkunci'),
  equipped('Equipped', 'Terpasang');

  const DecorationFilter(this.en, this.id);
  final String en, id;
  String label(bool indonesian) => indonesian ? id : en;
}

@immutable
class DecorationProduct {
  const DecorationProduct(
    this.id,
    this.title,
    this.collection,
    this.description,
    this.descriptionEn, {
    this.remote,
  });
  final String id, title, description, descriptionEn;
  final DecorationCollection collection;
  final CosmeticItem? remote;
  String get collectionTitle => remote?.collection ?? collection.title;
  DecorationSlot get slot => remote?.slot ?? DecorationSlot.avatar;
  String copy(bool indonesian) => indonesian ? description : descriptionEn;

  String summary(bool indonesian) {
    final (id, en) = switch (this.id) {
      'prisma' => ('Kilau bintang dua warna.', 'A two-tone star halo.'),
      'pearl' => ('Pusaran cahaya emas.', 'A swirl of gold.'),
      'fire' => ('Planet kecil di cincin api.', 'Orbit a ring of fire.'),
      'ufo' => ('Sorotan dari luar angkasa.', 'An alien spotlight.'),
      'astronaut' => ('Helm penjelajah angkasa.', 'Ready for liftoff.'),
      'hearts' => ('Mekar penuh cinta.', 'Love in full bloom.'),
      'cat' => ('Kumis dan pipi merona.', 'Whiskers and blush.'),
      'thunder' => ('Petir biru dan api emas.', 'Lightning and flame.'),
      'rain' => ('Keringat dingin.', 'An awkward moment.'),
      'bubble' => ('Air mata di pipi.', 'Tears welling up.'),
      'sweat' => ('Bingung atau gugup?', 'Confused or nervous?'),
      'rays' => ('Ledakan amarah.', 'A burst of anger.'),
      'bats' => ('Aura listrik ungu.', 'A violet aura.'),
      'ghost' => ('Roh kecil melayang.', 'A wandering spirit.'),
      'twinkle' => ('Kelip bintang emas.', 'Twinkling gold stars.'),
      'headset' => ('Lampu hijau neon.', 'Neon green lights.'),
      'wraith' => ('Kabut ungu berhantu.', 'Haunted violet mist.'),
      _ => (description, descriptionEn),
    };
    return indonesian ? id : en;
  }

  bool matches(String query) {
    if (query.isEmpty) return true;
    final name = title.toLowerCase();
    if (name.contains(query) || collectionTitle.toLowerCase().contains(query)) return true;
    if (slot == DecorationSlot.effect &&
        (id.contains(query) ||
            (name.contains('(') && name.replaceAll('(', '').replaceAll(')', '').contains(query)))) {
      return true;
    }
    return description.toLowerCase().contains(query) ||
        descriptionEn.toLowerCase().contains(query) ||
        summary(true).toLowerCase().contains(query) ||
        summary(false).toLowerCase().contains(query);
  }
}

@immutable
class DecorationStatus {
  const DecorationStatus({
    required this.equipped,
    required this.allowed,
    required this.kind,
    required this.favorite,
  });
  final bool equipped, allowed, favorite;
  final String kind;
  bool get premium => kind == 'premium';
  bool get free => kind == 'free';
  bool get locked => !allowed && !equipped;

  bool matches(DecorationFilter filter) => switch (filter) {
    DecorationFilter.all => true,
    DecorationFilter.owned => allowed || equipped,
    DecorationFilter.favorites => favorite,
    DecorationFilter.free => free,
    DecorationFilter.premium => premium,
    DecorationFilter.exclusive => kind == 'event' || kind == 'achievement',
    DecorationFilter.locked => locked,
    DecorationFilter.equipped => equipped,
  };

  DecorationFilter get label => equipped
      ? DecorationFilter.equipped
      : allowed
      ? (free ? DecorationFilter.free : DecorationFilter.owned)
      : premium
      ? DecorationFilter.premium
      : DecorationFilter.locked;
}
