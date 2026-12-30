import 'dart:convert';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart'
    show novaApiBaseUrl;

/// No provider credentials, redirects or cross-origin bearer tokens in a client build.
abstract final class NovaGateway {
  static final base = Uri.parse(
    '${novaApiBaseUrl.replaceFirst(RegExp(r'/+$'), '')}/nchat/v2/',
  );
  static bool get available =>
      base.scheme == 'https' &&
      base.userInfo.isEmpty &&
      base.host.isNotEmpty &&
      !base.hasQuery &&
      !base.hasFragment;

  static Uri endpoint(String operation) {
    if (!available ||
        !const {
          'legacy',
          'auth/google',
          'auth/google/link',
          'auth/google/unlink',
          'auth/email/verify',
          'auth/password/forgot',
          'auth/password/reset',
          'auth/password/change',
          'stickers/set',
          'stickers/link',
          'stickers/create',
          'stickers/add',
        }.contains(operation)) {
      throw const FormatException('invalid_nova_endpoint');
    }
    return base.resolve(operation);
  }

  static Future<http.Response> post(
    String operation,
    Map<String, dynamic> data, {
    String? idToken,
  }) async {
    final request = http.Request('POST', endpoint(operation))
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..bodyBytes = utf8.encode(jsonEncode(data));
    if (idToken != null) {
      request.headers['Authorization'] = 'Bearer $idToken';
      request.headers.addAll(
        await NovaSessionKey.headers(FirebaseAuth.instance.currentUser),
      );
    }
    if (operation.startsWith('stickers/')) await authorize(request);
    return http.Response.fromStream(
      await request.send().timeout(const Duration(seconds: 45)),
    );
  }

  static Future<void> authorize(http.BaseRequest request) async {
    if (request.url.origin != base.origin ||
        !request.url.path.startsWith('${base.path}stickers/')) {
      throw const FormatException('invalid_sticker_endpoint');
    }
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    final token = user == null ? null : await SessionTokens.read(user);
    request.headers.addAll(await NovaSessionKey.headers(user));
    if (token == null || token.isEmpty || auth.currentUser?.uid != user?.uid)
      throw StateError('sign_in_required');
    request.followRedirects = false;
    request.headers['Authorization'] = 'Bearer $token';
  }
}
