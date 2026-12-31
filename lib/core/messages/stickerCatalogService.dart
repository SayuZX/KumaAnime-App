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
  final String packId;
  final int assetVersion;
  final int width;
  final int height;
  final bool? animated;

  const CatalogSticker({
    required this.fileUniqueId,
    required this.emoji,
    required this.format,
    required this.url,
    this.thumbUrl,
    required this.order,
    this.packId = '',
    this.assetVersion = 1,
    this.width = 512,
    this.height = 512,
    this.animated,
  });

  factory CatalogSticker.fromMap(Map<String, dynamic> map, {String? packId}) => CatalogSticker(
    packId: packId ?? (map['packId'] ?? '').toString(),
    assetVersion: _positive(map['assetVersion'], 1, 2147483647),
    width: _positive(map['width'], 512, 4096),
    height: _positive(map['height'], 512, 4096),
    animated: map['animated'] is bool ? map['animated'] as bool : null,
    fileUniqueId: (map['fileUniqueId'] ?? '').toString(),
    emoji: (map['emoji'] ?? '').toString(),
    format: (map['format'] ?? 'static').toString(),
    url: (map['url'] ?? '').toString(),
    thumbUrl: (map['thumbUrl'] ?? '').toString(),
    order: (map['order'] is num) ? (map['order'] as num).toInt() : 0,
  );

  Map<String, dynamic> toMap() => {
    'packId': packId,
    'assetVersion': assetVersion,
    'width': width,
    'height': height,
    if (animated != null) 'animated': animated,
    'fileUniqueId': fileUniqueId,
    'emoji': emoji,
    'format': format,
    'url': url,
    'thumbUrl': thumbUrl,
    'order': order,
  };

  static int _positive(Object? value, int fallback, int max) =>
      value is int && value > 0 && value <= max ? value : fallback;

  bool get renderable => url.startsWith('tg:') || url.startsWith('https://');
  String get stickerId => fileUniqueId;
  String get codec => switch (format.toLowerCase()) {
    'animated' => url.startsWith('tg:') ? 'tgs' : 'lottie',
    'tgs' => 'tgs',
    'video' || 'webm' => 'webm',
    'json' || 'lottie' => 'lottie',
    'gif' => 'gif',
    'jpg' || 'jpeg' => 'jpg',
    'png' => 'png',
    _ => 'webp',
  };

  Map<String, dynamic> get metadata {
    if (stickerId.isEmpty || packId.isEmpty) return const {};
    final thumb = _thumb;
    final source = Uri.tryParse(url);
    final preview = Uri.tryParse(thumb);
    final safePreview = url.startsWith('tg:')
        ? thumb.startsWith('tg:')
        : preview?.scheme == 'https' && preview?.userInfo == '' &&
            preview?.host == source?.host && preview?.port == source?.port;
    return {
      'stickerId': stickerId,
      'packId': packId,
      'assetVersion': assetVersion,
      'format': codec,
      'animated': animated ?? const {'tgs', 'webm', 'gif', 'lottie'}.contains(codec),
      'width': width,
      'height': height,
      if (safePreview && thumb != url) 'thumbnail': thumb,
    };
  }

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
    final name = (map['name'] ?? '').toString();
    final items =
        raw
            .whereType<Map>()
            .map((e) => CatalogSticker.fromMap(Map<String, dynamic>.from(e), packId: name))
            .where((s) => s.renderable)
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
    return CatalogPack(
      name: name,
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

  List<CatalogPack> _packs = const [];
  final _byId = <(String, String, int), CatalogSticker>{};
  String? _catalogOwner;
  DateTime? _expires;

  CatalogSticker? findById(String packId, String stickerId, int assetVersion) =>
      _catalogOwner == _memberUid() ? _byId[(packId, stickerId, assetVersion)] : null;
  String? _error;
  List<CatalogSticker> _recents = [];

  List<CatalogPack> get packs => _catalogOwner == _memberUid() ? _packs : const [];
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
    _recents.removeWhere((s) => s.url == sticker.url ||
        sticker.stickerId.isNotEmpty && s.stickerId == sticker.stickerId && s.packId == sticker.packId);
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
    final uid = _memberUid();
    if (_catalogOwner != uid) {
      _catalogOwner = uid;
      _reading = null;
      _expires = null;
      _packs = const [];
      _byId.clear();
      _formatByUrl.clear();
    }
    if (_reading != null) return _reading!;
    if (!force && _expires?.isAfter(DateTime.now()) == true) return;
    final work = _reading = _loadCatalog(uid);
    try {
      await work;
    } finally {
      if (identical(_reading, work)) _reading = null;
    }
  }

  Future<void> _loadCatalog(String? uid) async {
    final store = _store;
    if (store == null) return;
    _error = null;
    try {
      final snap = await store.collection(collection).get();
      if (_memberUid() != uid || _catalogOwner != uid) return;
      final packs = snap.docs
              .map((doc) => CatalogPack.fromMap(doc.data()))
              .where((p) => p.name.isNotEmpty && p.stickers.isNotEmpty)
              .toList()
            ..sort(
              (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
            );
      _packs = List.unmodifiable(packs);
      _formatByUrl.clear();
      _byId.clear();
      for (final pack in _packs) {
        for (final sticker in pack.stickers) {
          _formatByUrl[sticker.url] = sticker.format;
          _byId[(pack.name, sticker.stickerId, sticker.assetVersion)] = sticker;
        }
      }
      _expires = DateTime.now().add(snap.fromCache
          ? const Duration(seconds: 10) : const Duration(minutes: 15));
    } catch (err) {
      _error = 'unavailable';
      Logs.messages.log('Sticker catalog unavailable: ${err.runtimeType}');
    }
  }
}
