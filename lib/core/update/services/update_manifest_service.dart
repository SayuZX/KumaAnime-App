import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/firebaseBootstrap.dart';
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaApiBaseUrl;

import '../models/manifest.dart';
import '../models/update_state.dart';
import '../storage/update_store.dart';
import '../verification/update_verifier.dart';

class UpdateManifestService {
  UpdateManifestService(
    this.store, {
    http.Client? client,
    Future<String?> Function()? authorize,
  }) : _client = client ?? http.Client(),
       _authorize = authorize ?? _internalToken;
  static const _publicBase = String.fromEnvironment(
    'NOVA_UPDATE_BASE_URL',
    defaultValue: 'https://nova.axiomcreative.xyz/api',
  );
  static Uri get origin =>
      requireHttps(_publicBase.replaceFirst(RegExp(r'/+$'), ''));
  static Uri get internalOrigin =>
      requireHttps(novaApiBaseUrl.replaceFirst(RegExp(r'/+$'), ''));
  final UpdateStore store;
  final http.Client _client;
  final Future<String?> Function() _authorize;
  final _latest = <String, String>{};
  final _generations = <String, int>{};
  Iterable<String> get receipts => _latest.values;

  static Future<String?> _internalToken() async {
    if (!FirebaseBootstrap.initialized) return null;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.isAnonymous) return null;
    try {
      final token = await user.getIdTokenResult().timeout(
        const Duration(seconds: 5),
      );
      if (user.uid == FirebaseAuth.instance.currentUser?.uid &&
          token.claims?['novaInternal'] == true)
        return token.token;
    } on FirebaseAuthException {
      return null;
    } on TimeoutException {
      return null;
    }
    return null;
  }

  Future<bool> get internalAllowed async => (await _authorize()) != null;

  Future<Map<String, String>> headers(String channel) async {
    if (channel != 'internal') return const {};
    final token = await _authorize();
    if (token == null) throw const UpdateFailure('unauthorized');
    return {
      'Authorization': 'Bearer $token',
      if (FirebaseBootstrap.initialized)
        ...await NovaSessionKey.headers(FirebaseAuth.instance.currentUser),
    };
  }

  Future<void> open() async {
    final map = await store.load('latest');
    for (final channel in updateChannels) {
      if (map[channel] case {
        'digest': final String digest,
        'generation': final int generation,
      }) {
        _latest[channel] = digest;
        _generations[channel] = generation;
      }
    }
  }

  Future<UpdateManifest?> cached(String channel) async {
    final digest = _latest[channel];
    if (digest == null) return null;
    await headers(channel);
    return store.receipt(digest, channel);
  }

  Future<UpdateManifest> fetch(String channel) async {
    if (!updateChannels.contains(channel))
      throw const UpdateFailure('unauthorized');
    const timeout = Duration(seconds: 15);
    final auth = await headers(channel);
    Future<http.StreamedResponse> request(Uri base) {
      final uri = requireHttps('$base/updates/manifest?channel=$channel');
      return _client
          .send(
            http.Request('GET', uri)
              ..followRedirects = false
              ..headers.addAll(auth),
          )
          .timeout(timeout);
    }

    final base = store.verifier.originFor(channel);
    var response = await request(base);
    // During a gateway rollout only a missing public route may fall back to
    // Task 18. Never retry a bad signature, rollback or authenticated request.
    if (channel != 'internal' &&
        response.statusCode == HttpStatus.notFound &&
        base == origin &&
        internalOrigin != base) {
      await response.stream.listen(null).cancel();
      response = await request(internalOrigin);
    }
    if (response.statusCode != HttpStatus.ok ||
        (response.contentLength ?? 0) > UpdateVerifier.maxEnvelope) {
      await response.stream.listen(null).cancel();
      throw UpdateFailure(switch (response.statusCode) {
        401 || 403 => 'unauthorized',
        >= 500 => 'offline',
        _ => 'manifest',
      });
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response.stream.timeout(timeout)) {
      if (bytes.length + part.length > UpdateVerifier.maxEnvelope)
        throw const UpdateFailure('manifest');
      bytes.add(part);
    }
    final manifest = await store.verifier.verify(bytes.takeBytes(), channel);
    final generation = _generations[channel] ?? 0;
    if (manifest.generation < generation ||
        (manifest.generation == generation &&
            manifest.digest != _latest[channel])) {
      throw const UpdateFailure('verification');
    }
    await store.cache(manifest);
    await store.save('latest', {
      for (final entry in _latest.entries)
        entry.key: {
          'digest': entry.value,
          'generation': _generations[entry.key],
        },
      channel: {'digest': manifest.digest, 'generation': manifest.generation},
    });
    _latest[channel] = manifest.digest;
    _generations[channel] = manifest.generation;
    return manifest;
  }

  void close() => _client.close();
}
