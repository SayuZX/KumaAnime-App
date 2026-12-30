import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/commons/enums/hiveEnums.dart';

import 'catalog.dart';

/// The public policy feed needs no account, authorization token or device ID.
class PolicyRepository {
  PolicyRepository({http.Client Function()? client, AssetBundle? bundle})
    : _client = client ?? http.Client.new,
      _bundle = bundle ?? rootBundle;

  static final instance = PolicyRepository();
  static const _maxBytes = 512 * 1024;
  final http.Client Function() _client;
  final AssetBundle _bundle;
  final _inFlight = <String, Future<PolicyCatalog?>>{};
  final _recent = <String, DateTime>{};
  final _loaded = <String, PolicyCatalog>{};
  String _key(String language) => 'nova.policies.v1:$language';

  Box? get _cache {
    final name = HiveBox.kumaanime.boxName;
    return Hive.isBoxOpen(name) ? Hive.box(name) : null;
  }

  Future<PolicyCatalog> local(String language) async {
    final loaded = _loaded[language];
    if (loaded != null) return loaded;
    final source = await _bundle.loadString('assets/policies/$language.json');
    var catalog = PolicyCatalog.parse(source, language);
    final cached = _cache?.get(_key(language));
    if (cached is String) {
      try {
        final saved = PolicyCatalog.parse(cached, language);
        if (saved.supersedes(catalog)) catalog = saved;
      } on FormatException {
        // A malformed cache must not disable the bundled reader.
      }
    }
    return _loaded.putIfAbsent(language, () => catalog);
  }

  Future<PolicyCatalog?> refresh(String language, {bool force = false}) {
    final checked = _recent[language];
    if (!force &&
        checked != null &&
        DateTime.now().difference(checked) < const Duration(minutes: 15)) {
      return Future.value(_loaded[language]);
    }
    return _inFlight.putIfAbsent(
      language,
      () => _sync(language).whenComplete(() {
        _inFlight.remove(language);
      }),
    );
  }

  Future<PolicyCatalog?> _sync(String language) async {
    final current = await local(language);
    final client = _client();
    try {
      final source = await _download(
        client,
        language,
      ).timeout(const Duration(seconds: 7));
      final next = PolicyCatalog.parse(source, language);
      if (next.revision != current.revision) {
        if (!next.supersedes(current)) return null;
        await _cache?.put(_key(language), source);
        _loaded[language] = next;
      }
      _recent[language] = DateTime.now();
      return _loaded[language];
    } on TimeoutException {
      return null;
    } on IOException {
      return null;
    } on http.ClientException {
      return null;
    } on HiveError {
      return null;
    } on FormatException {
      return null;
    } finally {
      client.close();
    }
  }

  Future<String> _download(http.Client client, String language) async {
    final uri = Uri.https(policyHost, '/policies/$language.json');
    final request = http.Request('GET', uri)..followRedirects = false;
    final response = await client.send(request);
    if (response.statusCode != 200 ||
        (response.contentLength ?? 0) > _maxBytes) {
      throw http.ClientException('Policy feed unavailable', uri);
    }
    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxBytes) {
        throw const FormatException('oversized feed');
      }
      bytes.add(chunk);
    }
    return utf8.decode(bytes.takeBytes());
  }
}
