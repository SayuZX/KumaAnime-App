import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/monetization/monetizationBackend.dart';
import 'package:kumaanime/features/nchat/settings/storage/usage.dart';

const accountChanged = MonetizationException(
  'unauthenticated',
  'sign_in_required',
);

const novaApiBaseUrl = String.fromEnvironment(
  'NOVA_API_BASE_URL',
  defaultValue: 'https://ai.axiomcreative.xyz/nova-api',
);

Uri novaMemberEndpoint(String name, {String baseUrl = novaApiBaseUrl}) {
  final base = Uri.tryParse(baseUrl);
  if (base == null ||
      base.scheme != 'https' ||
      base.host.isEmpty ||
      base.userInfo.isNotEmpty ||
      base.hasQuery ||
      base.hasFragment ||
      baseUrl.contains(RegExp(r'[\s\\]')) ||
      base.port <= 0 ||
      base.port > 65535 ||
      !const {
        'data',
        'live',
        'friendshipChange',
        'friendshipDiscover',
        'contentRequestChange',
        'contentRequestComment',
        'verifiedGetStatus',
        'verifiedClaim',
        'verifiedBotSeed',
        'verifiedBotCommand',
        'questGetState',
        'questClaim',
        'orbsUnlockCosmetic',
        'avatarDecorationAccess',
        'avatarDecorationApply',
        'nchatSpace',
        'nchatSearch',
        'catalog',
        'novaContent',
        'nchatSecurity',
        'nchatStanding',
        'registration',
        'media',
        'nchatCallRoom',
        'socialProfile',
        'novaLeaderboard',
        'novaProgression',
        'nchatLocation',
        'nchatMessage',
        'nchatBoard',
        'nchatGuild',
        'nchatClan',
        'worldSync',
        'worldPresence',
      }.contains(name)) {
    throw const FormatException('invalid_nova_endpoint');
  }
  return base.replace(
    pathSegments: [
      ...base.pathSegments.where((part) => part.isNotEmpty),
      'nchat',
      'v2',
      name,
    ],
  );
}

class NovaMemberException implements Exception {
  const NovaMemberException(this.code, this.message, [this.details]);
  final String code;
  final String message;
  final Object? details;

  @override
  String toString() => 'NovaMemberException($code, $message)';
}

const _memberChanged = NovaMemberException(
  'unauthenticated',
  'account_changed',
);
const _memberUnavailable = NovaMemberException(
  'unavailable',
  'backend_unavailable',
);
const _offline = NovaMemberException('unavailable', 'network_unavailable');

Future<Map<String, dynamic>> novaMemberCall(
  String name,
  Duration timeout,
  Map<String, dynamic> data, {
  Future<void>? abortTrigger,
}) async {
  final endpoint = novaMemberEndpoint(name);
  final auth = FirebaseAuth.instance;
  final user = auth.currentUser;
  if (user == null || user.isAnonymous || data['owner'] != user.uid) {
    throw _memberChanged;
  }
  final client = http.Client();
  try {
    final token = await SessionTokens.read(user).timeout(timeout);
    final proof = await NovaSessionKey.headers(user).timeout(timeout);
    if (token == null || token.isEmpty || auth.currentUser?.uid != user.uid) {
      throw _memberChanged;
    }
    final request =
        http.AbortableRequest('POST', endpoint, abortTrigger: abortTrigger)
          ..followRedirects = false
          ..headers['Authorization'] = 'Bearer $token'
          ..headers.addAll(proof)
          ..headers['Content-Type'] = 'application/json'
          ..bodyBytes = utf8.encode(jsonEncode(data));
    final response = await client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
    if (name.startsWith('nchat')) {
      NChatUsage.instance.transfer(
        user.uid,
        kind: TrafficKind.messages,
        up: request.bodyBytes.length,
        down: response.bodyBytes.length,
      );
    }
    if (auth.currentUser?.uid != user.uid) throw _memberChanged;
    return novaMemberResponse(response);
  } on TimeoutException {
    throw const NovaMemberException('deadline-exceeded', 'backend_unavailable');
  } on FirebaseAuthException catch (error) {
    if (error.code == 'network-request-failed') throw _offline;
    if (error.code == 'too-many-requests') {
      throw const NovaMemberException(
        'resource-exhausted',
        'too_many_requests',
      );
    }
    throw _memberChanged;
  } on PlatformException {
    throw _memberUnavailable;
  } on http.ClientException {
    throw _offline;
  } on IOException {
    throw _offline;
  } finally {
    client.close();
  }
}

Map<String, dynamic> novaMemberResponse(http.Response response) {
  Object? body;
  try {
    body = jsonDecode(utf8.decode(response.bodyBytes));
  } on FormatException {
    if (response.statusCode == 200) {
      throw const NovaMemberException('internal', 'invalid_response');
    }
  }
  if (body is Map<String, dynamic>) {
    final result = body['result'];
    final error = body['error'];
    if (response.statusCode == 200 &&
        result is Map<String, dynamic> &&
        error == null) {
      return result;
    }
    if (error is Map<String, dynamic> &&
        error['code'] is String &&
        _code.hasMatch(error['code'] as String)) {
      final message = error['message'];
      throw NovaMemberException(
        error['code'] as String,
        message is String && _reason.hasMatch(message)
            ? message
            : 'backend_unavailable',
        error['details'],
      );
    }
  }
  if (response.statusCode == 401) throw _memberChanged;
  if (response.statusCode == 403) {
    throw const NovaMemberException('permission-denied', 'not_allowed');
  }
  if (response.statusCode == 404) {
    throw const NovaMemberException('not-found', 'unknown_endpoint');
  }
  if (response.statusCode == 408 || response.statusCode == 504) {
    throw const NovaMemberException('deadline-exceeded', 'request_timeout');
  }
  if (response.statusCode == 409 || response.statusCode == 412) {
    throw const NovaMemberException('aborted', 'sync_conflict');
  }
  if (response.statusCode == 400 || response.statusCode == 422) {
    throw const NovaMemberException('invalid-argument', 'invalid_request');
  }
  if (response.statusCode == 429) {
    throw const NovaMemberException('resource-exhausted', 'too_many_requests');
  }
  if (response.statusCode == 200) {
    throw const NovaMemberException('internal', 'invalid_response');
  }
  throw _memberUnavailable;
}

String get billingUid {
  final user = FirebaseAuth.instance.currentUser;
  if (user == null || user.isAnonymous) throw accountChanged;
  return user.uid;
}

void requireBillingUid(String expected) {
  if (billingUid != expected) throw accountChanged;
}

final _reason = RegExp(r'^[a-z][a-z0-9_]{0,79}$');
final _code = RegExp(r'^[a-z][a-z0-9-]{0,39}$');

Future<Map<String, dynamic>> callNovaFunction(
  String name, [
  Map<String, dynamic> data = const {},
]) async {
  final user = FirebaseAuth.instance.currentUser;
  final uid = user?.uid;
  if (user == null || uid == null) throw accountChanged;
  if (novaApiBaseUrl.isNotEmpty) {
    return _callNovaHttp(user, uid, name, data);
  }
  try {
    final callable = FirebaseFunctions.instanceFor(region: 'asia-southeast2')
        .httpsCallable(
          name,
          options: HttpsCallableOptions(timeout: const Duration(seconds: 30)),
        );
    final result = await callable.call<Object?>(data);
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw accountChanged;
    final response = result.data;
    if (response is! Map) {
      throw const MonetizationException('internal', 'invalid_response');
    }
    return Map<String, dynamic>.from(response);
  } on FirebaseFunctionsException catch (error) {
    final reason = error.message ?? '';
    throw MonetizationException(
      error.code,
      _reason.hasMatch(reason) ? reason : 'backend_unavailable',
    );
  } on TimeoutException {
    throw const MonetizationException(
      'deadline-exceeded',
      'backend_unavailable',
    );
  } on PlatformException {
    throw const MonetizationException('unavailable', 'backend_unavailable');
  }
}

Future<Map<String, dynamic>> _callNovaHttp(
  User user,
  String uid,
  String name,
  Map<String, dynamic> data,
) async {
  final base = novaApiBaseUrl.endsWith('/')
      ? novaApiBaseUrl.substring(0, novaApiBaseUrl.length - 1)
      : novaApiBaseUrl;
  try {
    final token = await SessionTokens.read(user);
    if (token == null ||
        token.isEmpty ||
        FirebaseAuth.instance.currentUser?.uid != uid) {
      throw accountChanged;
    }
    final endpoint = Uri.tryParse('$base/$name');
    if (endpoint == null || endpoint.scheme != 'https' || endpoint.host.isEmpty ||
        endpoint.userInfo.isNotEmpty || endpoint.hasQuery || endpoint.hasFragment ||
        !RegExp(r'^[A-Za-z][A-Za-z0-9]*$').hasMatch(name)) {
      throw const MonetizationException('unavailable', 'backend_unavailable');
    }
    final request = http.Request('POST', endpoint)
      ..followRedirects = false
      ..headers.addAll({
        'Authorization': 'Bearer $token',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
      })
      ..bodyBytes = utf8.encode(jsonEncode(data));
    final client = http.Client();
    final http.Response response;
    try {
      response = await client.send(request).then(http.Response.fromStream).timeout(const Duration(seconds: 30));
    } finally {
      client.close();
    }
    if (FirebaseAuth.instance.currentUser?.uid != uid) throw accountChanged;
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      decoded = null;
    }
    if (response.statusCode == 200) {
      if (decoded is! Map) {
        throw const MonetizationException('internal', 'invalid_response');
      }
      return Map<String, dynamic>.from(decoded);
    }
    final errMap = decoded is Map ? decoded : const <Object?, Object?>{};
    final rawCode = errMap['code']?.toString() ?? '';
    final rawReason = errMap['reason']?.toString() ?? '';
    final code = _code.hasMatch(rawCode)
        ? rawCode
        : response.statusCode == 401
        ? 'unauthenticated'
        : response.statusCode == 403
        ? 'permission-denied'
        : response.statusCode == 404
        ? 'not-found'
        : response.statusCode == 429
        ? 'resource-exhausted'
        : 'unavailable';
    throw MonetizationException(
      code,
      _reason.hasMatch(rawReason) ? rawReason : 'backend_unavailable',
    );
  } on MonetizationException {
    rethrow;
  } on FirebaseAuthException {
    throw accountChanged;
  } on TimeoutException {
    throw const MonetizationException(
      'deadline-exceeded',
      'backend_unavailable',
    );
  } on SocketException {
    throw const MonetizationException('unavailable', 'backend_unavailable');
  } on http.ClientException {
    throw const MonetizationException('unavailable', 'backend_unavailable');
  } on PlatformException {
    throw const MonetizationException('unavailable', 'backend_unavailable');
  }
}
