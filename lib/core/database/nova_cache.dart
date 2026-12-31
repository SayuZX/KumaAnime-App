part of 'nova_store.dart';

/// Only cache complete, previously authorized views. A different predicate,
/// cursor, owner, guest/member status or API origin must never hit that view.
final class _ReadCache {
  _ReadCache(_Account account)
      : _namespace = _hash(_encode([
          novaMemberEndpoint('data').toString(), account.uid, account.guest,
        ]));

  final String _namespace;
  static const _maxEntries = 192;
  static const _maxBytes = 256 * 1024;
  static const _name = 'nova_views_v1';
  static Future<void> _pending = Future.value();

  static String _hash(String text) => sha256.convert(utf8.encode(text)).toString();

  static Future<LazyBox<String>> _open() => Hive.isBoxOpen(_name)
      ? Future.value(Hive.lazyBox<String>(_name))
      : Hive.openLazyBox<String>(_name);

  // Prefixes group all pages of a collection with its document reads for
  // invalidation. Never persist login, private profile, call, or invite data.
  String _prefix(String collection) => _hash('$_namespace:$collection');

  String? _collection(String path) {
    final parts = path.split('/');
    switch (parts.first) {
      case 'app_config':
        if (path != 'app_config/nova_seasonal') return null;
      case 'users':
        if (parts.length < 3 || !const {'friends', 'blocks'}.contains(parts[2])) {
          return null;
        }
      case 'chats':
        // Room headers include rotating invite links. ChatService already
        // persists its own inbox projection independently of the wire cache.
        if (parts.length < 3 || parts[2] != 'board') return null;
      case 'nchat_directory':
      case 'nchat_quests':
      case 'nchat_channels':
      case 'stickerCatalog':
      case 'content_requests':
      case 'anime_social':
      case 'world_seasons':
        break;
      case 'clans':
        if (parts.length > 2 && !const {'members', 'world', 'guild'}.contains(parts[2])) {
          return null;
        }
      default:
        return null;
    }
    return parts.length.isEven ? path.substring(0, path.lastIndexOf('/')) : path;
  }

  String? key(String path, String spec) {
    final collection = _collection(path);
    return collection == null ? null : '${_prefix(collection)}:${_hash(spec)}';
  }

  Future<_Result?> get(String key, String path) async {
    try {
      await _pending;
      final box = await _open();
      final raw = await box.get(key);
      if (raw == null) return null;
      final result = _Result(_decode(raw), cached: true);
      result.validateRows(path);
      return result;
    } on FormatException {
      unawaited(remove(key));
    } on FirebaseException {
      unawaited(remove(key));
    } on HiveError {
      return null;
    } on FileSystemException {
      return null;
    }
    return null;
  }

  // A stale disk write must not race ahead of a subsequent delete, permission
  // change or offline read. Do not block online subscribers on disk I/O.
  static Future<void> _change(Future<void> Function(LazyBox<String>) write) =>
      _pending = _pending.then((_) async {
        try {
          await write(await _open());
        } on HiveError {
          return;
        } on FileSystemException {
          return;
        }
      });

  Future<void> put(String key, _Result result) {
    final raw = _encode(result.result);
    if (raw.length > _maxBytes || utf8.encode(raw).length > _maxBytes) {
      return remove(key);
    }
    return _change((box) async {
      if (!box.containsKey(key) && box.length >= _maxEntries) {
        await box.deleteAt(0);
      }
      await box.put(key, raw);
    });
  }

  Future<void> remove(String key) => _change((box) => box.delete(key));

  Future<void> invalidate(List<_Data> writes) async {
    final collections = <String>{};
    for (final write in writes) {
      final collection = _collection(write['path'] as String);
      if (collection != null) collections.add(collection);
    }
    if (collections.isEmpty) return;
    final prefixes = collections.map(_prefix).toSet();
    await _change((box) async {
      final stale = box.keys.whereType<String>()
          .where((key) => prefixes.contains(key.substring(0, 64)))
          .toList(growable: false);
      if (stale.isNotEmpty) await box.deleteAll(stale);
    });
  }
}
