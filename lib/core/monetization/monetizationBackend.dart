import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:kumaanime/core/app/appsScriptClient.dart';
import 'package:kumaanime/core/app/logging.dart';
import 'package:kumaanime/core/app/runtimeKeys.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart' show NovaMemberException, novaMemberCall;

class MonetizationException implements Exception {
  final String code;
  final String reason;

  const MonetizationException(this.code, this.reason);

  @override
  String toString() => 'MonetizationException($code, $reason)';
}

class MonetizationBackend {
  MonetizationBackend._();

  static final MonetizationBackend instance = MonetizationBackend._();

  String get _endpoint => RuntimeKeys.driveUploadUrl;

  bool get available =>
      _endpoint.isNotEmpty && RuntimeKeys.driveUploadToken.isNotEmpty;

  String? get uid => FirebaseAuth.instance.currentUser?.uid;

  bool get signedIn {
    final user = FirebaseAuth.instance.currentUser;
    return user != null && !user.isAnonymous;
  }

  Future<Map<String, dynamic>> call(
    String action, [
    Map<String, dynamic> data = const {},
    bool authenticated = true,
  ]) async {
    const memberActions = {
      'verified.status': 'verifiedGetStatus',
      'verified.claim': 'verifiedClaim',
      'verified.botSeed': 'verifiedBotSeed',
      'verified.botCommand': 'verifiedBotCommand',
      'orbs.balance': 'verifiedGetStatus',
      'orbs.unlockCosmetic': 'orbsUnlockCosmetic',
      'quest.state': 'questGetState',
      'quest.claim': 'questClaim',
    };
    final command = memberActions[action];
    if (command != null) {
      try {
        return await novaMemberCall(command, const Duration(seconds: 20), {...data, 'owner': uid});
      } on NovaMemberException catch (error) {
        throw MonetizationException(error.code, error.message);
      }
    }
    if (!available) {
      throw const MonetizationException('unavailable', 'backend_unavailable');
    }

    final user = authenticated ? FirebaseAuth.instance.currentUser : null;
    if (authenticated && user == null) {
      throw const MonetizationException(
        'unauthenticated',
        'sign_in_required',
      );
    }

    try {
      try {
        return await _request(action, data, user, forceRefresh: false);
      } on MonetizationException catch (err) {
        if (user == null || !_requiresFreshToken(err)) rethrow;
        return await _request(action, data, user, forceRefresh: true);
      }
    } on MonetizationException {
      rethrow;
    } catch (err) {
      Logs.app.log('[MONETIZATION] $action failed: $err');
      throw MonetizationException('unavailable', err.toString());
    }
  }

  Future<Map<String, dynamic>> _request(
    String action,
    Map<String, dynamic> data,
    User? user, {
    required bool forceRefresh,
  }) async {
    final idToken = user == null ? null : await user.getIdToken(forceRefresh);
    if (user != null && (idToken == null || idToken.isEmpty)) {
      throw const MonetizationException(
        'unauthenticated',
        'sign_in_required',
      );
    }

    final response = await AppsScriptClient.postJson(_endpoint, {
      'action': action,
      'token': RuntimeKeys.driveUploadToken,
      if (idToken != null) 'idToken': idToken,
      'data': data,
    });
    final raw = response.body.trim();
    Object? decoded;
    if (raw.isNotEmpty) {
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        decoded = null;
      }
    }
    if (decoded is! Map) {
      final html = raw.startsWith('<');
      Logs.app.log(
        '[MONETIZATION] $action bad response ${response.statusCode}'
        '${html ? ' (html, not json)' : ''}',
      );
      throw MonetizationException(
        'internal',
        html
            ? 'html_response_${response.statusCode}'
            : 'bad_response_${response.statusCode}',
      );
    }
    if (decoded['ok'] != true) {
      final code = '${decoded['code'] ?? 'internal'}';
      final reason = '${decoded['reason'] ?? code}';
      Logs.app.log('[MONETIZATION] $action failed: $code $reason');
      throw MonetizationException(code, reason);
    }
    final payload = decoded['data'];
    return payload is Map ? Map<String, dynamic>.from(payload) : const {};
  }

  static bool _requiresFreshToken(MonetizationException error) =>
      error.code == 'unauthenticated' &&
      (error.reason == 'invalid_token' ||
          error.reason == 'sign_in_required' ||
          error.reason == 'token_expired');
}
