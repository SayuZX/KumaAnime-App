import 'package:kumaanime/core/database/nova_store.dart';
import 'package:hive/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

class CatalogSticker {
  final String fileUniqueId;
  final String emoji;
  final String format;
  final String url;
  final String? thumbUrl;
  final int order;

  const CatalogSticker({
    required this.fileUniqueId,
    required this.emoji,
    required this.format,
    required this.url,
    this.thumbUrl,
    required this.order,
  });

  factory CatalogSticker.fromMap(Map<String, dynamic> map) => CatalogSticker(
        fileUniqueId: (map['fileUniqueId'] ?? '').toString(),
        emoji: (map['emoji'] ?? '').toString(),
        format: (map['format'] ?? 'static').toString(),
        url: (map['url'] ?? '').toString(),
        thumbUrl: (map['thumbUrl'] ?? '').toString(),
        order: (map['order'] is num) ? (map['order'] as num).toInt() : 0,
      );

  Map<String, dynamic> toMap() => {
        'fileUniqueId': fileUniqueId,
        'emoji': emoji,
        'format': format,
        'url': url,
        'thumbUrl': thumbUrl,
        'order': order,
      };

  bool get renderable => url.isNotEmpty;

  String get _thumb => thumbUrl ?? '';
  String get previewUrl => _thumb.isNotEmpty ? _thumb : url;

  bool get previewIsStatic => _thumb.isNotEmpty || format == 'static';
}

class CatalogPack {
  final String name;
  final String title;
  final String packFormat;
  final List<CatalogSticker> stickers;

  const CatalogPack({
    required this.name,
    required this.title,
    required this.packFormat,
    required this.stickers,
  });

  factory CatalogPack.fromMap(Map<String, dynamic> map) {
    final raw = (map['stickers'] as List?) ?? const [];
    final items = raw
        .whereType<Map>()
        .map((e) => CatalogSticker.fromMap(Map<String, dynamic>.from(e)))
        .where((s) => s.renderable)
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return CatalogPack(
      name: (map['name'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      packFormat: (map['packFormat'] ?? 'static').toString(),
      stickers: items,
    );
  }
}

class StickerCatalogService {
  StickerCatalogService._();

  static final StickerCatalogService instance = StickerCatalogService._();

  static const String collection = 'stickerCatalog';
  static const String _recentsKey = 'sticker_catalog_recents';
  static const int _recentsCap = 24;

  List<CatalogPack> _packs = [];
  bool _loaded = false;
  bool _loading = false;
  String? _error;
  List<CatalogSticker> _recents = [];

  List<CatalogPack> get packs => List.unmodifiable(_packs);
  bool get loaded => _loaded;
  bool get loading => _loading;
  String? get error => _error;
  List<CatalogSticker> get recents => List.unmodifiable(_recents);

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> _loadRecents() async {
    final box = await _box();
    final raw = (box.get(_recentsKey) as List?) ?? const [];
    _recents = raw
        .whereType<Map>()
        .map((e) => CatalogSticker.fromMap(Map<String, dynamic>.from(e)))
        .where((s) => s.renderable)
        .toList();
  }

  Future<void> addRecent(CatalogSticker sticker) async {
    _recents.removeWhere((s) => s.url == sticker.url);
    _recents.insert(0, sticker);
    if (_recents.length > _recentsCap) {
      _recents = _recents.sublist(0, _recentsCap);
    }
    final box = await _box();
    await box.put(_recentsKey, _recents.map((s) => s.toMap()).toList());
  }

  Future<void> clearRecents() async {
    _recents = [];
    final box = await _box();
    await box.delete(_recentsKey);
  }

  static final Map<String, String> _formatByUrl = {};

  /// Format recorded for a catalog sticker URL, or null when the URL is not a
  /// catalog sticker. Drive links carry no extension, so the renderer cannot
  /// infer whether the bytes are WEBP, Lottie JSON, or WEBM without this.
  static String? formatOfUrl(String url) {
    if (url.isEmpty) return null;
    final known = _formatByUrl[url];
    if (known != null) return known;
    if (url.startsWith('https://drive.google.com/uc?')) return 'static';
    return null;
  }

  Future<void> load({bool force = false}) async {
    if (_loading) return;
    if (_loaded && !force) return;
    await _loadRecents();
    if (!FirebaseBootstrap.supportsMobile) {
      _loaded = true;
      return;
    }
    _loading = true;
    _error = null;
    try {
      final snap =
          await NovaStore.instance.collection(collection).get();
      _packs = snap.docs
          .map((doc) => CatalogPack.fromMap(doc.data()))
          .where((p) => p.name.isNotEmpty && p.stickers.isNotEmpty)
          .toList()
        ..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      for (final pack in _packs) {
        for (final sticker in pack.stickers) {
          _formatByUrl[sticker.url] = sticker.format;
        }
      }
      _loaded = true;
    } catch (err) {
      _error = err.toString();
      Logs.messages.log('sticker catalog load failed: $err');
    } finally {
      _loading = false;
    }
  }
}
