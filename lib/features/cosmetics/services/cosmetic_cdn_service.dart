import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../cache/cosmetic_cache_manager.dart';
import '../models/cosmetic_item.dart';

String _digest(Uint8List data) => sha256.convert(data).toString();

class NovaCosmeticCdnService {
  NovaCosmeticCdnService({http.Client? client, NovaCosmeticCacheManager? cache})
    : _client = client ?? http.Client(),
      _cache = cache ?? NovaCosmeticCacheManager();

  static final instance = NovaCosmeticCdnService();
  static const _defaultBase = String.fromEnvironment('NOVA_CDN_BASE_URL');
  static const _defaultPin = String.fromEnvironment('NOVA_CATALOG_SHA256');
  static const _manifest = 'manifests/catalog-v3.1.json';
  static const _maxCatalog = 2 << 20;
  static const _ttl = Duration(hours: 6);
  static const _assetTtl = Duration(days: 7);
  final NovaCosmeticCacheManager _cache;
  final http.Client _client;
  final _loads = <String, Future<Uint8List>>{};
  final catalog = ValueNotifier<Map<String, CosmeticItem>>(const {});
  Uri? _base;
  String _pin = '';
  int _generation = 0;
  DateTime? _expires;
  Future<void>? _loading;
  bool failed = false;
  bool get configured => _base != null;

  void configure([Map<String, dynamic>? config]) {
    final url = config?['cdnBaseUrl'] ?? _defaultBase;
    final hash = config?['catalogSha256'] ?? _defaultPin;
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
        (CosmeticAsset.digest.hasMatch(hash) || (kDebugMode && hash.isEmpty));
    final base = valid
        ? uri.replace(
            path: '${uri.path.replaceFirst(RegExp(r'/+$'), '')}/cosmetics/',
          )
        : null;
    if (base == _base && _pin == hash) return;
    _generation++;
    _base = base;
    _pin = valid ? hash : '';
    _loading = null;
    _expires = null;
    failed = false;
    catalog.value = const {};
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
    final uri = base.resolve(_manifest);
    final key = sha256.convert(utf8.encode('$uri#$pin')).toString();
    try {
      final stored = await _cache.read(key, _maxCatalog);
      if (stored != null && (pin.isEmpty || await _hash(stored.data) == pin)) {
        try {
          final items = await compute(CosmeticItem.decode, stored.data);
          if (generation != _generation) return;
          catalog.value = items;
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
      catalog.value = items;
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
      final timer = Timer(const Duration(seconds: 8), abort.complete);
      try {
        final request = http.AbortableRequest(
          'GET',
          uri,
          abortTrigger: abort.future,
        )..followRedirects = false;
        final response = await _client.send(request);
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
        await for (final chunk in response.stream) {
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
    _cache.dispose();
    catalog.dispose();
  }
}
