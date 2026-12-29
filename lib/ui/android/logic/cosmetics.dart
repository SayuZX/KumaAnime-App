class CosmeticItem {
  final String id;
  final String name;
  final String emoji;
  final bool premium;

  const CosmeticItem({
    required this.id,
    required this.name,
    required this.emoji,
    this.premium = false,
  });
}

const List<CosmeticItem> profileFrames = [
  CosmeticItem(id: '', name: 'None', emoji: '⬜'),
  CosmeticItem(id: 'gold', name: 'Gold Frame', emoji: '🟨'),
  CosmeticItem(id: 'neon', name: 'Neon Frame', emoji: '🟪', premium: true),
  CosmeticItem(id: 'sakura', name: 'Sakura Frame', emoji: '🌸', premium: true),
  CosmeticItem(id: 'ember', name: 'Ember Frame', emoji: '🔥', premium: true),
];

const List<CosmeticItem> serverTags = [
  CosmeticItem(id: '', name: 'None', emoji: '➖'),
  CosmeticItem(id: 'ruby', name: 'Ruby', emoji: '💎'),
  CosmeticItem(id: 'otaku', name: 'Otaku', emoji: '🍥'),
  CosmeticItem(id: 'sensei', name: 'Sensei', emoji: '🎓', premium: true),
  CosmeticItem(id: 'legend', name: 'Legend', emoji: '🐉', premium: true),
];

CosmeticItem cosmeticById(List<CosmeticItem> list, String id) =>
    list.firstWhere((e) => e.id == id, orElse: () => list.first);
