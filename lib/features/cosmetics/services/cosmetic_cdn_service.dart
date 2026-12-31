import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/update/storage/resource_assets.dart';
import 'package:kumaanime/core/update/storage/resource_manager.dart';

import '../cache/cosmetic_cache_manager.dart';
import '../models/cosmetic_item.dart';

String _digest(Uint8List data) => sha256.convert(data).toString();

class NovaCosmeticCdnService {
  NovaCosmeticCdnService({http.Client? client, NovaCosmeticCacheManager? cache})
    : _client = client ?? http.Client(),
      _cache = cache ?? NovaCosmeticCacheManager();

  static final instance = NovaCosmeticCdnService().._bindPacks();
  static const _defaultBase = String.fromEnvironment('NOVA_CDN_BASE_URL');
  static const _defaultPin = String.fromEnvironment('NOVA_CATALOG_SHA256');
  // Cold-start guest catalog. Signed-in clients follow the NovaStore pin.
  static const _bootstrap = {
    'cdnBaseUrl': 'https://ai.axiomcreative.xyz',
    'originalsSha256': '1f6b9a60d25a6e387fa277068fe1fa6ae0905274d7216bed302f99e5123ec02b',
  };
  static const _manifest = 'manifests/catalog-v3.1.json';
  static const _maxCatalog = 4 << 20;
  static const _ttl = Duration(hours: 6);
  static const _assetTtl = Duration(days: 7);
  final NovaCosmeticCacheManager _cache;
  final http.Client _client;
  final _loads = <String, Future<Uint8List>>{};
  final catalog = ValueNotifier<Map<String, CosmeticItem>>(const {});
  Map<String, CosmeticItem> _remote = const {}, _local = const {};
  ResourceManager? _packs;
  int _revision = 0;

  void _bindPacks() {
    ResourceScope.current.addListener(_switchManager);
    _switchManager();
  }

  void _switchManager() {
    _packs?.removeListener(_loadPacks);
    _packs = ResourceScope.current.value;
    _packs?.addListener(_loadPacks);
    unawaited(_loadPacks());
  }

  Future<void> _loadPacks() async {
    final revision = ++_revision;
    final next = <String, CosmeticItem>{};
    for (final id in const ['avatar', 'effects', 'nameplates']) {
      final manager = _packs;
      final file = manager?.file(id, _manifest);
      if (manager == null || file == null) continue;
      try {
        if (await file.length() > _maxCatalog) continue;
        final bytes = await manager.read(id, _manifest);
        final items = await compute(CosmeticItem.decode, bytes);
        final hashes = manager.release(id)?.checksums;
        for (final item in items.values) {
          if (hashes?[item.motion.path] == item.motion.sha256 && hashes?[item.thumbnail.path] == item.thumbnail.sha256) {
            next[item.id] = item;
          }
        }
      } on Exception catch (error) {
        debugPrint('Invalid cosmetic pack: ${error.runtimeType}');
      }
    }
    if (revision == _revision && (next.isNotEmpty || _local.isNotEmpty)) {
      _local = next;
      _publish(_remote);
    }
  }

  void _publish(Map<String, CosmeticItem> items) {
    _remote = items;
    // V3 resource packs must not replace a signed original with flattened media.
    catalog.value = _local.isEmpty || _originals ? items : Map.unmodifiable({..._local, ...items});
  }
  Uri? _base;
  String _pin = '';
  bool _originals = false;
  int _generation = 0;
  DateTime? _expires;
  Future<void>? _loading;
  bool failed = false;
  bool get configured => _base != null;

  void configure([Map<String, dynamic>? config]) {
    if (kReleaseMode && _defaultBase.isEmpty) config ??= _bootstrap;
    final url = config?['cdnBaseUrl'] ?? _defaultBase;
    final originals = config?['originalsSha256'] != null;
    final hash = config?['originalsSha256'] ?? config?['catalogSha256'] ?? _defaultPin;
    final uri = url is String ? Uri.tryParse(url) : null;
    final valid =
        uri != null &&
        uri.host.isNotEmpty &&
        uri.userInfo.isEmpty &&
        !uri.hasQuery &&
        !uri.hasFragment &&
        (uri.scheme == 'https' ||
            (kDebugMode &&
                uri.scheme == 'http' &&
                (uri.host == 'localhost' || uri.host == '127.0.0.1'))) &&
        hash is String &&
        (CosmeticAsset.digest.hasMatch(hash) || (!originals && kDebugMode && hash.isEmpty));
    final base = valid
        ? uri.replace(
            path: '${uri.path.replaceFirst(RegExp(r'/+$'), '')}/cosmetics/',
          )
        : null;
    if (base == _base && _pin == hash && originals == _originals) return;
    final keep = valid && originals && _originals && base == _base;
    _originals = originals;
    _generation++;
    _base = base;
    _pin = valid ? hash : '';
    _loading = null;
    _expires = null;
    failed = false;
    if (!keep) _publish(const {});
  }

  Future<void> refresh({bool force = false}) {
    final base = _base;
    if (base == null || (!force && _expires?.isAfter(DateTime.now()) == true)) {
      return Future.value();
    }
    return _loading ??= _refresh(base, _pin, _generation, force);
  }

  Future<void> _refresh(
    Uri base,
    String pin,
    int generation,
    bool force,
  ) async {
    final uri = base.resolve(_originals ? 'manifests/$pin.json' : _manifest);
    final key = sha256.convert(utf8.encode('$uri#$pin')).toString();
    try {
      final stored = await _cache.read(key, _maxCatalog);
      if (stored != null && (pin.isEmpty || await _hash(stored.data) == pin)) {
        try {
          final items = await compute(CosmeticItem.decode, stored.data);
          if (generation != _generation) return;
          _publish(items);
          _expires = stored.stored.add(_ttl);
          if (!force && _expires!.isAfter(DateTime.now())) return;
        } on Object catch (error) {
          debugPrint('Invalid cached catalog: ${error.runtimeType}');
        }
      }
      final data = await _download(uri, _maxCatalog, pin);
      final items = await compute(CosmeticItem.decode, data);
      if (generation != _generation) return;
      failed = false;
      _expires = DateTime.now().add(_ttl);
      _publish(items);
      await _cache.put(key, data);
    } catch (error) {
      if (generation != _generation) return;
      failed = true;
      _expires = DateTime.now().add(const Duration(seconds: 30));
      debugPrint('Cosmetics catalog: ${error.runtimeType}');
    } finally {
      if (generation == _generation) _loading = null;
    }
  }

  @visibleForTesting
  void primeForTest(CosmeticAsset asset, Uint8List data) {
    if (_digest(data) != asset.sha256)
      throw const FormatException('Invalid fixture');
    _cache.remember(asset.sha256, data);
  }

  Future<Uint8List> load(CosmeticAsset asset) {
    final key = asset.sha256;
    final hit = _cache.hot(key);
    if (hit != null && hit.length == asset.bytes) return Future.value(hit);
    return _loads.putIfAbsent(key, () async {
      try {
        for (final id in const ['avatar', 'effects', 'nameplates']) {
          if (_packs?.release(id)?.checksums[asset.path] != key) continue;
          final bytes = await _packs!.read(id, asset.path);
          if (bytes.length != asset.bytes || await _hash(bytes) != key) throw const FormatException('Invalid pack asset');
          _cache.remember(key, bytes);
          return bytes;
        }
        final stored = await _cache.read(key, asset.bytes);
        final valid =
            stored != null &&
            stored.data.length == asset.bytes &&
            await _hash(stored.data) == key;
        if (valid && stored.stored.add(_assetTtl).isAfter(DateTime.now())) {
          _cache.remember(key, stored.data);
          return stored.data;
        }
        final base = _base;
        if (base == null) throw const HttpException('CDN not configured');
        try {
          final bytes = await _download(
            base.resolve(asset.path),
            asset.bytes,
            key,
            exact: true,
          );
          _cache.remember(key, bytes);
          await _cache.put(key, bytes);
          return bytes;
        } on Exception {
          if (!valid) rethrow;
          _cache.remember(key, stored.data);
          return stored.data;
        }
      } finally {
        _loads.remove(key);
      }
    });
  }

  Future<String> _hash(Uint8List bytes) => bytes.length > 128 << 10
      ? compute(_digest, bytes)
      : Future.value(_digest(bytes));

  Future<Uint8List> _download(
    Uri uri,
    int limit,
    String hash, {
    bool exact = false,
  }) async {
    for (var attempt = 0; ; attempt++) {
      final abort = Completer<void>();
      final timer = Timer(const Duration(seconds: 15), abort.complete);
      try {
        final request = http.AbortableRequest(
          'GET',
          uri,
          abortTrigger: abort.future,
        )..followRedirects = false;
        final response = await _client.send(request);
        timer.cancel();
        if (response.statusCode != 200 ||
            (response.contentLength ?? 0) > limit) {
          await response.stream.listen(null).cancel();
          if (response.statusCode >= 500 || response.statusCode == 429) {
            throw http.ClientException('CDN unavailable', uri);
          }
          throw HttpException(
            'Invalid CDN response ${response.statusCode}',
            uri: uri,
          );
        }
        final sink = BytesBuilder(copy: false);
        // Slow links can take minutes for the largest originals. Only stall
        // time, not total transfer time, determines a network timeout.
        await for (final chunk in response.stream.timeout(const Duration(seconds: 15))) {
          if (sink.length + chunk.length > limit)
            throw const FormatException('Asset too large');
          sink.add(chunk);
        }
        final bytes = sink.takeBytes();
        if ((exact && bytes.length != limit) ||
            (hash.isNotEmpty && await _hash(bytes) != hash)) {
          throw const FormatException('Cosmetic checksum mismatch');
        }
        return bytes;
      } on Exception catch (error) {
        if (attempt >= 1 ||
            (error is! http.ClientException &&
                error is! SocketException &&
                error is! FormatException))
          rethrow;
      } finally {
        timer.cancel();
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  void dispose() {
    _generation++;
    _client.close();
    _revision++;
    _packs?.removeListener(_loadPacks);
    ResourceScope.current.removeListener(_switchManager);
    _cache.dispose();
    catalog.dispose();
  }
}
