import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:crypto/crypto.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

import 'encryption.dart';
import 'reference.dart';

const _offline = NovaMemberException('unavailable', 'media_offline');
const _changed = NovaMemberException('unauthenticated', 'account_changed');

/// Keep-alive and registration are scoped to one signed-in user, not a room.
/// An opaque marker in chat never supplies a host, redirect or access token.
class MediaGateway {
  factory MediaGateway(String owner) {
    if (owner.isEmpty || _uid != owner) throw _changed;
    final previous = _session;
    if (previous != null && previous.current) return previous;
    reset();
    return _session = MediaGateway._(owner);
  }

  MediaGateway._(this.owner);
  static String? get _uid {
    final user = FirebaseAuth.instance.currentUser;
    return user == null || user.isAnonymous ? null : user.uid;
  }

  static MediaGateway? _session;
  static void invalidateRegistration(String uid) {
    final active = _session;
    if (active?.owner == uid) {
      active!._registered = null;
      active._renew = null;
    }
  }

  static void reset() {
    final previous = _session;
    _session = null;
    previous?._client.close();
  }

  final String owner;
  final _client = http.Client();
  static const _timeout = Duration(seconds: 30);
  Future<MediaIdentity>? _registered;
  DateTime? _renew;
  bool get current => identical(this, _session) && _uid == owner;

  Future<MediaIdentity> _register() async {
    try {
      final identity = await MediaIdentity.load(owner);
      await _json('register', {'publicKey': identity.publicKey}, identity);
      _renew = DateTime.now().add(const Duration(minutes: 10));
      return identity;
    } on Object {
      _registered = null;
      rethrow;
    }
  }

  Future<MediaIdentity> _device() {
    if (_renew?.isBefore(DateTime.now()) == true) {
      _registered = null;
      _renew = null;
    }
    return _registered ??= _register();
  }

  Future<Map<String, dynamic>> call(
    String action, [
    Map<String, dynamic> data = const {},
  ]) async {
    if (!RegExp(r'^[a-zA-Z]+$').hasMatch(action))
      throw ArgumentError('media_action');
    final identity =
        action == 'policy' || action == 'backupHint' || action == 'monitor'
        ? null
        : await _device();
    if (action == 'register') return {'device': identity!.device};
    return _json(action, data, identity);
  }

  Future<Map<String, dynamic>> _json(
    String action,
    Map<String, dynamic> data,
    MediaIdentity? identity,
  ) async {
    final response = await _send('POST', _uri(action), identity, json: data);
    return novaMemberResponse(response);
  }

  Future<String> publish(
    String room,
    String operation,
    Map<String, dynamic> message,
  ) async {
    final response = await _send(
      'POST',
      novaMemberEndpoint('nchatMessage'),
      await _device(),
      json: {
        'owner': owner,
        'id': room,
        'action': 'send',
        'clientMessageId': operation,
        'message': message,
      },
    );
    final result = novaMemberResponse(response);
    if (result['id'] case final String id when id.isNotEmpty) return id;
    throw const NovaMemberException('internal', 'message_id');
  }

  Uri _uri(String suffix) {
    final endpoint = novaMemberEndpoint('media');
    return endpoint.replace(path: '${endpoint.path}/$suffix');
  }

  Uri _chunk(String id, int index) {
    mediaReference(id);
    if (index < 0) throw RangeError.value(index);
    return _uri('$id/$index');
  }

  Future<void> put(String id, int index, Uint8List bytes, String digest) async {
    final response = await _send(
      'PUT',
      _chunk(id, index),
      await _device(),
      payload: bytes,
      headers: {'X-Nova-Digest': digest},
    );
    final result = novaMemberResponse(response);
    if (result['next'] is! int || result['next'] <= index) {
      throw const NovaMemberException('aborted', 'chunk_not_confirmed');
    }
  }

  Future<Uint8List> get(String id, int index, String ticket) async {
    final response = await _send(
      'GET',
      _chunk(id, index),
      await _device(),
      headers: {'X-Nova-Ticket': ticket},
    );
    if (response.statusCode != 200) {
      try {
        novaMemberResponse(response);
      } on NovaMemberException catch (error) {
        if (response.statusCode == 403 &&
            error.message != 'media_ticket_expired') {
          _registered = null;
        }
        rethrow;
      }
    }
    final digest = response.headers['x-nova-digest'];
    if (digest == null ||
        digest != sha256.convert(response.bodyBytes).toString())
      throw const NovaMemberException('data-loss', 'media_integrity');
    return response.bodyBytes;
  }

  Future<http.Response> _send(
    String verb,
    Uri uri,
    MediaIdentity? identity, {
    Map<String, dynamic>? json,
    Uint8List? payload,
    Map<String, String> headers = const {},
  }) async {
    if (!current) throw _changed;
    final abort = Completer<void>();
    try {
      final token = await SessionTokens.read(FirebaseAuth.instance.currentUser!)
          .timeout(_timeout);
      final proof = await NovaSessionKey.headers(
        FirebaseAuth.instance.currentUser,
      ).timeout(_timeout);
      if (token == null || token.isEmpty || !current) throw _changed;
      final request =
          http.AbortableRequest(verb, uri, abortTrigger: abort.future)
            ..followRedirects = false
            ..headers.addAll({
              'Authorization': 'Bearer $token',
              ...proof,
              'X-Nova-Owner': owner,
              if (identity != null) ...{
                'X-Nova-Device': identity.device,
                'X-Nova-Proof': identity.proof,
              },
              if (json != null) 'Content-Type': 'application/json',
              if (payload != null) 'Content-Type': 'application/octet-stream',
              ...headers,
            });
      if (payload != null) request.bodyBytes = payload;
      if (json != null) request.bodyBytes = utf8.encode(jsonEncode(json));
      final response = await _client.send(request).timeout(_timeout);
      final data = BytesBuilder(copy: false);
      const maximum = 5 * 1024 * 1024;
      await for (final part in response.stream.timeout(_timeout)) {
        if (!current) throw _changed;
        if (data.length + part.length > maximum)
          throw const FormatException('media_response_size');
        data.add(part);
      }
      if (!current) throw _changed;
      NChatUsage.instance.transfer(
        owner,
        up: request.contentLength,
        down: data.length,
        kind: verb == 'POST' ? TrafficKind.messages : TrafficKind.media,
      );
      final result = http.Response.bytes(
        data.takeBytes(),
        response.statusCode,
        headers: response.headers,
      );
      // A chunk ticket expires independently of device registration. A
      // rejected grant still invalidates the registration on its own 403.
      if (result.statusCode == 401 ||
          result.statusCode == 403 && verb != 'GET') {
        _registered = null;
      }
      if (result.statusCode >= 500) throw _offline;
      return result;
    } on FirebaseAuthException catch (error) {
      if (error.code == 'network-request-failed') throw _offline;
      throw _changed;
    } on PlatformException {
      throw _offline;
    } on TimeoutException {
      throw _offline;
    } on IOException {
      throw _offline;
    } on http.ClientException {
      throw _offline;
    } finally {
      abort.complete();
    }
  }
}
