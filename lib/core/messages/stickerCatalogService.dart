import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/social/socialService.dart';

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
    final items =
        raw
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
  StickerCatalogService({
    required String? Function() memberUid,
    NovaStore? store,
  }) : _memberUid = memberUid,
       _store = store;

  static final instance = StickerCatalogService(
    memberUid: () => SocialService.instance.memberUid,
    store: FirebaseBootstrap.supportsMobile ? NovaStore.instance : null,
  );
  final String? Function() _memberUid;
  final NovaStore? _store;
  String? _recentOwner;
  Future<void>? _reading;

  static const String collection = 'stickerCatalog';
  static const String _recentsKey = 'sticker_catalog_recents';
  static const int _recentsCap = 24;

  List<CatalogPack> _packs = [];
  bool _loaded = false;
  String? _error;
  List<CatalogSticker> _recents = [];

  List<CatalogPack> get packs => List.unmodifiable(_packs);
  String? get error => _error;
  List<CatalogSticker> get recents =>
      _recentOwner == _memberUid() ? List.unmodifiable(_recents) : const [];

  Future<void> _loadRecents() async {
    final uid = _memberUid();
    if (_recentOwner == uid) return;
    _recentOwner = uid;
    _recents = [];
    if (uid == null) return;
    try {
      final raw = (await appBox()).get('$_recentsKey:$uid');
      if (_recentOwner != uid ||
          uid != _memberUid() ||
          raw is! List ||
          _recents.isNotEmpty)
        return;
      _recents = raw
          .whereType<Map>()
          .map((e) => CatalogSticker.fromMap(Map<String, dynamic>.from(e)))
          .where((s) => s.renderable)
          .take(_recentsCap)
          .toList();
    } catch (error) {
      Logs.messages.log('Sticker history unavailable: ${error.runtimeType}');
    }
  }

  Future<void> addRecent(CatalogSticker sticker) async {
    final uid = _memberUid();
    if (uid == null || uid != _recentOwner) return;
    _recents.removeWhere((s) => s.url == sticker.url);
    _recents.insert(0, sticker);
    if (_recents.length > _recentsCap) _recents.removeLast();
    try {
      final box = await appBox();
      if (uid != _recentOwner || uid != _memberUid()) return;
      await box.put(
        '$_recentsKey:$uid',
        _recents.map((s) => s.toMap()).toList(),
      );
    } catch (error) {
      Logs.messages.log('Sticker history not saved: ${error.runtimeType}');
    }
  }

  Future<bool> clearRecents() async {
    final uid = _memberUid();
    if (uid == null || uid != _recentOwner) return false;
    try {
      await (await appBox()).delete('$_recentsKey:$uid');
      if (uid != _recentOwner || uid != _memberUid()) return false;
      _recents = [];
      return true;
    } catch (error) {
      Logs.messages.log('Sticker history not cleared: ${error.runtimeType}');
      return false;
    }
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
    await _loadRecents();
    if (_reading != null) return _reading!;
    if (_loaded && !force) return;
    _reading = _loadCatalog();
    try {
      await _reading;
    } finally {
      _reading = null;
    }
  }

  Future<void> _loadCatalog() async {
    final store = _store;
    if (store == null) {
      _loaded = true;
      return;
    }
    _error = null;
    try {
      final snap = await store.collection(collection).get();
      _packs =
          snap.docs
              .map((doc) => CatalogPack.fromMap(doc.data()))
              .where((p) => p.name.isNotEmpty && p.stickers.isNotEmpty)
              .toList()
            ..sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
            );
      for (final pack in _packs) {
        for (final sticker in pack.stickers) {
          _formatByUrl[sticker.url] = sticker.format;
        }
      }
      _loaded = true;
    } catch (err) {
      _error = 'unavailable';
      Logs.messages.log('Sticker catalog unavailable: ${err.runtimeType}');
    }
  }
}
