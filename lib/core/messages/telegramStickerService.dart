import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/nova_gateway.dart';
import 'package:kumaanime/core/data/hive.dart';
import 'package:kumaanime/core/database/nova_store.dart';
import 'package:kumaanime/core/messages/stickerCatalogService.dart';
import 'package:kumaanime/core/social/socialService.dart';

final _fileId = RegExp(r'^[A-Za-z0-9_-]{1,512}$');
final _packName = RegExp(r'^[A-Za-z0-9_]{1,64}$');
final _link = RegExp(
  r'^(?:https?://)?(?:t\.me|telegram\.me)/addstickers/([A-Za-z0-9_]{1,64})/?(?:[?#][^\s]*)?$',
  caseSensitive: false,
);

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
    final file = map['file_id'];
    final unique = map['file_unique_id'];
    final thumb = map['thumbnail'] ?? map['thumb'];
    final preview =
        map['thumbnail_file_id'] ??
        (thumb is Map ? thumb['file_id'] : null) ??
        '';
    final emoji = map['emoji'] ?? '';
    final animated = map['is_animated'] ?? false;
    final video = map['is_video'] ?? false;
    if (file is! String ||
        !_fileId.hasMatch(file) ||
        unique is! String ||
        unique.length > 256 ||
        !_fileId.hasMatch(unique) ||
        preview is! String ||
        (preview.isNotEmpty && !_fileId.hasMatch(preview)) ||
        emoji is! String ||
        animated is! bool ||
        video is! bool ||
        (animated && video)) {
      throw const FormatException('invalid_sticker');
    }
    return TelegramSticker(
      fileId: file,
      uniqueId: unique,
      thumbnailFileId: preview,
      emoji: emoji,
      animated: animated,
      video: video,
    );
  }

  CatalogSticker toCatalog(int order) => CatalogSticker(
    fileUniqueId: uniqueId,
    emoji: emoji,
    format: video
        ? 'video'
        : animated
        ? 'animated'
        : 'static',
    url: '${TelegramStickerService.urlPrefix}$fileId',
    thumbUrl: thumbnailFileId.isEmpty
        ? null
        : '${TelegramStickerService.urlPrefix}$thumbnailFileId',
    order: order,
  );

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
    final name = map['name'];
    final title = map['title'];
    final raw = map['stickers'];
    if (name is! String ||
        !_packName.hasMatch(name) ||
        name == '__telegram_recent__' ||
        title is! String ||
        title.trim().isEmpty ||
        raw is! List ||
        raw.isEmpty ||
        raw.length > 256) {
      throw const FormatException('invalid_pack');
    }
    final seen = <String>{};
    final stickers = <TelegramSticker>[];
    for (final item in raw) {
      if (item is! Map) throw const FormatException('invalid_sticker');
      final sticker = TelegramSticker.fromMap(Map<String, dynamic>.from(item));
      if (!seen.add(sticker.fileId))
        throw const FormatException('duplicate_sticker');
      stickers.add(sticker);
    }
    return TelegramStickerPack(
      name: name,
      title: title.trim(),
      stickers: stickers,
    );
  }

  Map<String, dynamic> toMap() => {
    'name': name,
    'title': title,
    'stickers': stickers.map((s) => s.toMap()).toList(),
  };
}

enum StickerPackError {
  invalidName,
  unavailable,
  changedAccount,
  limit,
  failed,
}

class TelegramStickerService extends ChangeNotifier {
  TelegramStickerService({
    required NovaStore store,
    required String? Function() memberUid,
    Future<http.Response> Function(String, Map<String, dynamic>) post =
        NovaGateway.post,
  }) : _store = store,
       _memberUid = memberUid,
       _post = post;

  static final instance = TelegramStickerService(
    store: NovaStore.instance,
    memberUid: () => SocialService.instance.memberUid,
  );
  static const urlPrefix = 'tg:';
  static const freePackLimit = 3;
  static const _linkTtl = Duration(minutes: 45);
  static const _timeout = Duration(seconds: 15);
  final NovaStore _store;
  final String? Function() _memberUid;
  final Future<http.Response> Function(String, Map<String, dynamic>) _post;
  final _links = <String, _CachedLink>{};
  final _legacy = <String>{};
  String? _owner;
  String? _restoredUid;
  Future<void>? _loading;
  Future<bool>? _restoring;
  int _revision = 0;
  bool _writing = false;
  List<CatalogPack> _sections = const [];
  List<TelegramStickerPack> _packs = const [];

  String? get owner => _memberUid();
  List<CatalogPack> get packs => _owner == owner ? _sections : const [];
  bool get busy => _owner == owner && _writing;
  String _key(String uid) => 'telegram_sticker_packs:$uid';
  bool _current(String uid) =>
      uid == owner && _owner == uid && _store.currentUid == uid;

  void _publish(List<TelegramStickerPack> packs) {
    _packs = packs;
    _sections = List.unmodifiable(
      packs.map(
        (pack) => CatalogPack(
          name: pack.name,
          title: pack.title,
          packFormat: 'telegram',
          stickers: [
            for (final (i, item) in pack.stickers.indexed) item.toCatalog(i),
          ],
        ),
      ),
    );
    notifyListeners();
  }

  Future<void> load() {
    final uid = owner;
    if (_owner != uid) {
      _owner = uid;
      _revision++;
      _writing = false;
      _restoredUid = null;
      _restoring = null;
      _loading = null;
      _sections = const [];
      _packs = const [];
      _legacy.clear();
      _links.clear();
    }
    if (uid == null) return Future.value();
    return _loading ??= _readPacks(uid, _revision);
  }

  Future<void> _readPacks(String uid, int revision) async {
    try {
      final raw = (await appBox()).get(_key(uid));
      if (!_current(uid) || revision != _revision || raw is! List) return;
      final packs = <TelegramStickerPack>[];
      for (final row in raw.whereType<Map>()) {
        if (row['name'] == '__telegram_recent__') continue;
        try {
          final pack = TelegramStickerPack.fromMap(
            Map<String, dynamic>.from(row),
          );
          // Older clients persisted before the cloud write, even on rejection.
          if (row['synced'] != true) _legacy.add(pack.name);
          packs.add(pack);
        } on FormatException {
          continue;
        }
      }
      _publish(packs);
    } on HiveError catch (error) {
      Logs.messages.log('Sticker cache unavailable: ${error.runtimeType}');
    }
  }

  Future<void> _persist(String uid) async {
    final box = await appBox();
    if (!_current(uid)) return;
    await box.put(_key(uid), [
      for (final pack in _packs)
        {...pack.toMap(), 'synced': !_legacy.contains(pack.name)},
    ]);
  }

  void restoreFromCloudOnce() {
    if (owner == null || _restoredUid == owner && _owner == owner) return;
    unawaited(restoreFromCloud());
  }

  Future<bool> restoreFromCloud() async {
    final uid = owner;
    await load();
    if (uid == null || !_current(uid) || _writing) return false;
    if (_restoring != null) return _restoring!;
    final pending = _restore(uid, _revision);
    _restoring = pending;
    try {
      return await pending;
    } finally {
      if (identical(pending, _restoring)) _restoring = null;
    }
  }

  Future<bool> _restore(String uid, int revision) async {
    try {
      final page = await _store
          .collection('users/$uid/stickerPacks')
          .get(serverOnly: true);
      if (!_current(uid) || _revision != revision) return false;
      final remote = <String, TelegramStickerPack>{};
      for (final doc in page.docs) {
        final data = doc.data();
        if (data['source'] != 'telegram' || doc.id != data['name']) continue;
        try {
          remote[doc.id] = TelegramStickerPack.fromMap(data);
        } on FormatException {
          continue;
        }
      }
      _legacy.removeAll(remote.keys);
      _publish([
        ...remote.values,
        ..._packs.where((p) => _legacy.contains(p.name)),
      ]);
      await _persist(uid);
      if (!_current(uid) || _revision != revision) return false;
      _restoredUid = uid;
      return true;
    } catch (error) {
      Logs.messages.log('Sticker restore failed: ${error.runtimeType}');
      return false;
    }
  }

  static String normalizePackName(String input) {
    final value = input.trim();
    final name = _packName.hasMatch(value)
        ? value
        : _link.firstMatch(value)?.group(1) ?? '';
    return name.startsWith('__') && name.endsWith('__') ? '' : name;
  }

  Future<StickerPackError?> importPack(String rawName) {
    final name = normalizePackName(rawName);
    if (name.isEmpty) return Future.value(StickerPackError.invalidName);
    if (!NovaGateway.available)
      return Future.value(StickerPackError.unavailable);
    return _change(name, remove: false);
  }

  Future<StickerPackError?> removePack(String name) =>
      _change(name, remove: true);

  Future<StickerPackError?> _change(String name, {required bool remove}) async {
    final uid = owner;
    await load();
    if (uid == null || !_current(uid)) return StickerPackError.changedAccount;
    if (_writing) return StickerPackError.failed;
    final revision = ++_revision;
    _writing = true;
    notifyListeners();
    try {
      final collection = _store.collection('users/$uid/stickerPacks');
      TelegramStickerPack? pack;
      if (remove) {
        if (!_packs.any((p) => p.name == name)) return StickerPackError.failed;
        await collection.doc(name).delete();
      } else {
        final response = await _post('stickers/set', {
          'name': name,
        }).timeout(_timeout);
        if (!_current(uid) || revision != _revision)
          return StickerPackError.changedAccount;
        if (response.statusCode != 200) return StickerPackError.failed;
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (body is! Map ||
            body['ok'] != true ||
            body['result'] is! Map<String, dynamic>) {
          return StickerPackError.failed;
        }
        pack = TelegramStickerPack.fromMap(body['result']);
        if (pack.name.toLowerCase() != name.toLowerCase())
          return StickerPackError.failed;
        await collection.doc(pack.name).set({
          ...pack.toMap(),
          'source': 'telegram',
          'updatedAt': NovaField.serverTimestamp(),
        });
      }
      if (!_current(uid) || revision != _revision)
        return StickerPackError.changedAccount;
      final id = pack?.name ?? name;
      _legacy.remove(id);
      _publish([if (pack != null) pack, ..._packs.where((p) => p.name != id)]);
      await _persist(uid);
      return _current(uid) && revision == _revision
          ? null
          : StickerPackError.changedAccount;
    } on FirebaseException catch (error) {
      if (error.message == 'sticker_pack_limit') return StickerPackError.limit;
      return error.code == 'unauthenticated'
          ? StickerPackError.changedAccount
          : StickerPackError.failed;
    } catch (error) {
      Logs.messages.log('Sticker update failed: ${error.runtimeType}');
      return StickerPackError.failed;
    } finally {
      if (revision == _revision) {
        _writing = false;
        notifyListeners();
      }
    }
  }

  Future<String?> resolve(String reference) async {
    final uid = owner;
    final fileId = reference.startsWith(urlPrefix)
        ? reference.substring(urlPrefix.length)
        : reference;
    if (uid == null || !NovaGateway.available || !_fileId.hasMatch(fileId))
      return null;
    final cached = _links[fileId];
    if (cached != null && cached.uid == uid && !cached.expired)
      return cached.url;
    try {
      final res = await _post('stickers/link', {
        'file_id': fileId,
      }).timeout(_timeout);
      if (res.statusCode != 200 || uid != owner) return null;
      final body = jsonDecode(res.body);
      if (body is! Map || body['ok'] != true) return null;
      final path = body['path'];
      if (path is! String ||
          !RegExp(r'^stickers/file/[a-zA-Z0-9_-]+\.(webp|webm|tgs|jpg|png)$')
              .hasMatch(path))
        return null;
      final url = NovaGateway.base.resolve(path).toString();
      if (_links.length >= 512) _links.remove(_links.keys.first);
      _links[fileId] = _CachedLink(uid, url, DateTime.now().add(_linkTtl));
      return url;
    } catch (error) {
      Logs.messages.log('Sticker link failed: ${error.runtimeType}');
      return null;
    }
  }
}

class _CachedLink {
  const _CachedLink(this.uid, this.url, this.expiresAt);
  final String uid;
  final String url;
  final DateTime expiresAt;
  bool get expired => DateTime.now().isAfter(expiresAt);
}
