import 'dart:async';
import 'dart:convert';

import 'package:kumaanime/core/database/nova_store.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';
import 'package:kumaanime/core/messages/stickerCacheService.dart';
import 'package:kumaanime/core/monetization/subscriptionModels.dart';
import 'package:kumaanime/core/monetization/subscriptionService.dart';
import 'package:kumaanime/core/social/socialService.dart';

class TelegramSticker {
  final String fileId;
  final String uniqueId;
  final String thumbnailFileId;
  final String emoji;
  final bool animated;
  final bool video;

  const TelegramSticker({
    required this.fileId,
    required this.uniqueId,
    this.thumbnailFileId = '',
    this.emoji = '',
    this.animated = false,
    this.video = false,
  });

  factory TelegramSticker.fromMap(Map<String, dynamic> map) {
    return TelegramSticker(
      fileId: (map['file_id'] ?? '').toString(),
      uniqueId: (map['file_unique_id'] ?? '').toString(),
      thumbnailFileId:
          ((map['thumb'] as Map?)?['file_id'] ?? map['thumbnail_file_id'] ?? '')
              .toString(),
      emoji: (map['emoji'] ?? '').toString(),
      animated: map['is_animated'] == true,
      video: map['is_video'] == true,
    );
  }
  bool get renderable => fileId.isNotEmpty;

  String get renderReference =>
      thumbnailFileId.isNotEmpty ? thumbnailFileId : fileId;
  Map<String, dynamic> toMap() => {
        'file_id': fileId,
        'file_unique_id': uniqueId,
        'thumbnail_file_id': thumbnailFileId,
        'emoji': emoji,
        'is_animated': animated,
        'is_video': video,
      };
}

class TelegramStickerPack {
  final String name;
  final String title;
  final List<TelegramSticker> stickers;

  const TelegramStickerPack({
    required this.name,
    required this.title,
    required this.stickers,
  });

  factory TelegramStickerPack.fromMap(Map<String, dynamic> map) {
    final raw = (map['stickers'] as List?) ?? const [];
    return TelegramStickerPack(
      name: (map['name'] ?? '').toString(),
      title: (map['title'] ?? '').toString(),
      stickers: raw
          .whereType<Map>()
          .map((e) => TelegramSticker.fromMap(Map<String, dynamic>.from(e)))
          .toList(),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'title': title,
        'stickers': stickers.map((s) => s.toMap()).toList(),
      };
}

class TelegramStickerService {
  TelegramStickerService._();

  static final TelegramStickerService instance = TelegramStickerService._();

  static const String urlPrefix = 'tg:';
  static const String _recentPackName = '__telegram_recent__';
  static const String _packsKey = 'telegram_sticker_packs';
  static const Duration _linkTtl = Duration(minutes: 45);
  static const int freePackLimit = 3;

  final Map<String, _CachedLink> _links = {};
  List<TelegramStickerPack> _packs = [];
  String? _loadedKey;
  Future<void>? _loading;
  bool _missingTokenLogged = false;
  String? _restoredUid;

  String get _cacheKey {
    final owner = _uid;
    return owner == null ? _packsKey : '$_packsKey:$owner';
  }

  List<TelegramStickerPack> get packs =>
      _loadedKey == _cacheKey ? List.unmodifiable(_packs) : const [];

  List<TelegramStickerPack> get userPacks => _loadedKey == _cacheKey
      ? _packs.where((p) => p.name != _recentPackName).toList()
      : const [];

  int get packCount => userPacks.length;

  Entitlement? _plan;
  String? _planOwner;

  bool get hasPlan => _planOwner != null && _planOwner == _uid && _plan?.active == true;

  Future<void> refreshPlan() async {
    final uid = _uid;
    try {
      final state = await SubscriptionService.instance.fetchState();
      if (_uid == uid) {
        _planOwner = uid;
        _plan = state.entitlement;
      }
    } catch (_) {
      if (_uid == uid) _plan = null;
    }
  }

  bool get canImportMore => hasPlan || packCount < freePackLimit;

  int get remainingFreeSlots {
    if (hasPlan) return -1;
    final left = freePackLimit - packCount;
    return left < 0 ? 0 : left;
  }

  String get _token => RuntimeKeys.telegramBotToken;

  NovaStore get _db => NovaStore.instance;

  String? get _uid => SocialService.instance.uid;

  bool get _cloudAvailable =>
      FirebaseBootstrap.supportsMobile && _uid != null;

  NovaCollection? get _cloudPacks {
    final uid = _uid;
    if (!_cloudAvailable || uid == null) return null;
    return _db.collection('users').doc(uid).collection('stickerPacks');
  }

  bool get enabled {
    if (_token.isNotEmpty) return true;
    if (!_missingTokenLogged) {
      _missingTokenLogged = true;
      Logs.messages.log(
        "telegram stickers disabled: TELEGRAM_BOT_TOKEN not set",
      );
    }
    return false;
  }

  Future<Box> _box() async {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : await Hive.openBox(name);
  }

  Future<void> load() {
    final key = _cacheKey;
    if (_loadedKey == key) return _loading!;
    _loadedKey = key;
    _packs = [];
    return _loading = _readPacks(key);
  }

  Future<void> _readPacks(String key) async {
    try {
      final box = await _box();
      if (_loadedKey != key || key != _cacheKey) return;
      final raw = (box.get(key) as List?) ?? const [];
      _packs = raw
          .whereType<Map>()
          .map((e) => TelegramStickerPack.fromMap(Map<String, dynamic>.from(e)))
          .toList();
    } catch (err) {
      Logs.messages.log("telegram pack load failed: $err");
    }
  }

  Future<void> _persist() async {
    final key = _cacheKey;
    try {
      final box = await _box();
      if (_loadedKey != key || key != _cacheKey) return;
      await box.put(key, _packs.map((p) => p.toMap()).toList());
    } catch (err) {
      Logs.messages.log("telegram pack persist failed: $err");
    }
  }

  Future<void> _syncPackToCloud(TelegramStickerPack pack) async {
    if (pack.name == _recentPackName) return;
    final collection = _cloudPacks;
    if (collection == null) return;
    try {
      await collection.doc(pack.name).set({
        ...pack.toMap(),
        'source': 'telegram',
        'updatedAt': NovaField.serverTimestamp(),
      });
    } catch (err) {
      Logs.messages.log("telegram pack cloud sync failed: $err");
    }
  }

  Future<void> _deletePackFromCloud(String name) async {
    final collection = _cloudPacks;
    if (collection == null) return;
    try {
      await collection.doc(name).delete();
    } catch (err) {
      Logs.messages.log("telegram pack cloud delete failed: $err");
    }
  }

  void restoreFromCloudOnce() {
    if (!_cloudAvailable || _restoredUid == _uid) return;
    _restoredUid = _uid;
    unawaited(restoreFromCloud());
  }

  Future<void> restoreFromCloud({
    void Function(int done, int total)? onProgress,
  }) async {
    final owner = _uid;
    final collection = _cloudPacks;
    if (collection == null) return;
    await load();
    if (owner != _uid) return;
    try {
      final snap = await collection.get();
      if (owner != _uid || _loadedKey != _cacheKey) return;
      final remote = snap.docs
          .map((doc) => TelegramStickerPack.fromMap(doc.data()))
          .where((p) => p.name.isNotEmpty)
          .toList();
      if (remote.isEmpty) return;
      for (final pack in remote) {
        _packs.removeWhere((p) => p.name == pack.name);
        _packs.add(pack);
      }
      await _persist();
      var completed = 0;
      for (final pack in remote) {
        if (owner != _uid) return;
        await StickerCacheService.instance.downloadPack(pack);
        completed++;
        onProgress?.call(completed, remote.length);
      }
    } catch (err) {
      if (_restoredUid == owner) _restoredUid = null;
      Logs.messages.log("telegram pack cloud restore failed: $err");
    }
  }

  static String normalizePackName(String input) {
    var value = input.trim().split(RegExp(r'[?#]')).first;
    if (value.isEmpty) return value;
    final marker = RegExp(r'addstickers/([A-Za-z0-9_]+)');
    final match = marker.firstMatch(value);
    if (match != null) return match.group(1)!;
    if (value.contains('/')) value = value.split('/').last;
    return value.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '');
  }

  Future<String?> importPack(String rawName) async {
    if (!enabled) return 'no-token';
    final name = normalizePackName(rawName);
    if (name.isEmpty || name.length > 64) return 'invalid-name';

    final key = _cacheKey;
    await load();
    if (key != _cacheKey) return 'account-changed';
    final replacing = _packs.any((p) => p.name == name);
    if (!replacing && !canImportMore) return 'free-limit';

    try {
      final res = await http
          .get(
            Uri.parse('https://api.telegram.org/bot$_token/getStickerSet')
                .replace(queryParameters: {'name': name}),
          )
          .timeout(const Duration(seconds: 15));
      final body = jsonDecode(res.body);
      if (res.statusCode != 200) {
        final description = body is Map
            ? (body['description'] ?? 'http-${res.statusCode}').toString()
            : 'http-${res.statusCode}';
        Logs.messages.log(
          "getStickerSet HTTP ${res.statusCode} for $name: $description",
        );
        return description;
      }
      if (body is! Map || body['ok'] != true || body['result'] is! Map) {
        final description = body is Map
            ? (body['description'] ?? 'unknown').toString()
            : 'unknown';
        Logs.messages.log("getStickerSet failed for $name: $description");
        return description;
      }
      final pack = TelegramStickerPack.fromMap(
        Map<String, dynamic>.from(body['result'] as Map),
      );
      if (key != _cacheKey || _loadedKey != key) return 'account-changed';
      final known = _packs.any((p) => p.name == pack.name);
      if (!known && !canImportMore) return 'free-limit';
      _packs.removeWhere((p) => p.name == pack.name);
      _packs.insert(0, pack);
      await _persist();
      if (key != _cacheKey) return 'account-changed';
      await _syncPackToCloud(pack);
      Logs.messages.log("imported telegram pack ${pack.name}");
      return null;
    } catch (err) {
      Logs.messages.log("telegram pack import failed: $err");
      return err.toString();
    }
  }

  Future<void> removePack(String name) async {
    final key = _cacheKey;
    await load();
    if (key != _cacheKey) return;
    final matches = _packs.where((p) => p.name == name);
    final pack = matches.isEmpty ? null : matches.first;
    _packs.removeWhere((p) => p.name == name);
    await _persist();
    if (key != _cacheKey) return;
    await _deletePackFromCloud(name);
    if (pack != null) await StickerCacheService.instance.deletePackFiles(pack);
  }

  Future<void> rememberSticker(String reference) async {
    if (!enabled) return;
    final fileId = reference.startsWith(urlPrefix)
        ? reference.substring(urlPrefix.length)
        : reference;
    if (fileId.isEmpty) return;

    final key = _cacheKey;
    await load();
    if (key != _cacheKey) return;
    final recentIndex =
        _packs.indexWhere((pack) => pack.name == _recentPackName);
    final recent = recentIndex == -1
        ? <TelegramSticker>[]
        : List<TelegramSticker>.from(_packs[recentIndex].stickers);
    recent.removeWhere((sticker) => sticker.fileId == fileId);
    recent.insert(
      0,
      TelegramSticker(
        fileId: fileId,
        uniqueId: fileId,
      ),
    );
    final trimmed = recent.length > 48 ? recent.sublist(0, 48) : recent;
    final recentPack = TelegramStickerPack(
      name: _recentPackName,
      title: 'Recent',
      stickers: trimmed,
    );
    if (recentIndex != -1) _packs.removeAt(recentIndex);
    _packs.insert(0, recentPack);
    await _persist();
  }

  Future<String?> resolve(String reference) async {
    if (!enabled) return null;
    final fileId = reference.startsWith(urlPrefix)
        ? reference.substring(urlPrefix.length)
        : reference;
    if (fileId.isEmpty) return null;

    final cached = _links[fileId];
    if (cached != null && !cached.expired) return cached.url;

    try {
      final res = await http.get(
        Uri.parse('https://api.telegram.org/bot$_token/getFile')
            .replace(queryParameters: {'file_id': fileId}),
      );
      final body = jsonDecode(res.body);
      if (body is! Map || body['ok'] != true) return null;
      final path = (body['result']?['file_path'] ?? '').toString();
      if (path.isEmpty) return null;
      final url = 'https://api.telegram.org/file/bot$_token/$path';
      _links[fileId] = _CachedLink(url, DateTime.now().add(_linkTtl));
      return url;
    } catch (err) {
      Logs.messages.log("telegram getFile failed: $err");
      return null;
    }
  }
}

class _CachedLink {
  const _CachedLink(this.url, this.expiresAt);
  final String url;
  final DateTime expiresAt;
  bool get expired => DateTime.now().isAfter(expiresAt);
}
