import 'package:hive/hive.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

class StickerPack {
  final String id;
  final String name;
  final List<String> stickers;

  const StickerPack({
    required this.id,
    required this.name,
    required this.stickers,
  });
}

class StickerService {
  StickerService._();

  static final StickerService instance = StickerService._();

  static const _recentsKey = 'sticker_recents';
  static const _favoritesKey = 'sticker_favorites';

  List<String> _recents = [];
  List<String> _favorites = [];
  bool _loaded = false;

  static const packs = [
    StickerPack(
      id: 'kuma_faces',
      name: 'Nova Faces',
      stickers: [
        '😺',
        '😸',
        '😹',
        '😻',
        '😼',
        '😽',
        '🙀',
        '😿',
        '😾',
        '🐱',
        '🐈',
        '🐈‍⬛',
      ],
    ),
    StickerPack(
      id: 'anime_mood',
      name: 'Anime Mood',
      stickers: [
        '💢',
        '💥',
        '💫',
        '💦',
        '💨',
        '🕳️',
        '💤',
        '😤',
        '🥺',
        '😳',
        '🤯',
        '😱',
      ],
    ),
    StickerPack(
      id: 'kawaii',
      name: 'Kawaii',
      stickers: [
        '🌸',
        '🍥',
        '🍡',
        '🍙',
        '🍜',
        '🍱',
        '🎏',
        '🎐',
        '⛩️',
        '🗻',
        '🌊',
        '✨',
      ],
    ),
  ];

  List<String> get recents => _recents;
  List<String> get favorites => _favorites;

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> load() async {
    if (_loaded) return;
    final box = await _box();
    _recents = ((box.get(_recentsKey) as List?) ?? [])
        .map((e) => e.toString())
        .toList();
    _favorites = ((box.get(_favoritesKey) as List?) ?? [])
        .map((e) => e.toString())
        .toList();
    _loaded = true;
  }

  Future<void> addRecent(String sticker) async {
    await load();
    _recents.remove(sticker);
    _recents.insert(0, sticker);
    if (_recents.length > 24) _recents = _recents.sublist(0, 24);
    final box = await _box();
    await box.put(_recentsKey, _recents);
  }

  Future<void> toggleFavorite(String sticker) async {
    await load();
    if (_favorites.contains(sticker)) {
      _favorites.remove(sticker);
    } else {
      _favorites.insert(0, sticker);
    }
    final box = await _box();
    await box.put(_favoritesKey, _favorites);
  }
}
