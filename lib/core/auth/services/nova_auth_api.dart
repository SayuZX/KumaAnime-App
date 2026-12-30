import 'dart:async';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/app/nova_gateway.dart';
import 'package:kumaanime/core/monetization/novaFunctions.dart';
import 'package:kumaanime/features/nchat/settings/security/session_client.dart';

import 'session_tokens.dart';

abstract final class NovaAuthApi {
  static const _timeout = Duration(seconds: 25);
  static String get locale =>
      WidgetsBinding.instance.platformDispatcher.locale.languageCode == 'id'
      ? 'id'
      : 'en';

  static Future<Map<String, dynamic>> _request(
    String operation,
    Map<String, dynamic> data, {
    User? user,
  }) async {
    void checkOwner() {
      if (user == null) return;
      final current = FirebaseAuth.instance.currentUser;
      if (current?.uid != user.uid ||
          current?.isAnonymous != user.isAnonymous) {
        throw FirebaseAuthException(code: 'no-current-user');
      }
    }

    try {
      checkOwner();
      final token = user == null
          ? null
          : await SessionTokens.read(user).timeout(_timeout);
      checkOwner();
      if (user != null && (token == null || token.isEmpty)) {
        throw FirebaseAuthException(code: 'no-current-user');
      }
      final response = await NovaGateway.post(
        'auth/$operation',
        data,
        idToken: token,
      ).timeout(_timeout);
      checkOwner();
      return novaMemberResponse(response);
    } on NovaMemberException catch (error) {
      throw FirebaseAuthException(
        code: switch (error.message) {
          'expired' => 'expired',
          'weak_password' => 'weak-password',
          'invalid_email' => 'invalid-email',
          'email_already_in_use' => 'email-already-in-use',
          'google_mismatch' => 'google-mismatch',
          'invalid_google_token' ||
          'google_unavailable' => 'google-unavailable',
          'reauth_required' => 'requires-recent-login',
          _ when error.code == 'resource-exhausted' => 'too-many-requests',
          _ when error.code == 'unauthenticated' => 'user-token-expired',
          _ => 'unavailable',
        },
      );
    } on TimeoutException {
      throw FirebaseAuthException(code: 'network-request-failed');
    } on IOException {
      throw FirebaseAuthException(code: 'network-request-failed');
    } on http.ClientException {
      throw FirebaseAuthException(code: 'network-request-failed');
    } on PlatformException {
      throw FirebaseAuthException(code: 'unavailable');
    } on FormatException {
      throw FirebaseAuthException(code: 'unavailable');
    }
  }

  static Future<Map<String, dynamic>> google(User guest, String idToken) =>
      _request('google', {'idToken': idToken, 'locale': locale}, user: guest);

  static Future<void> linkGoogle(User user, String idToken) async {
    final result = await _request('google/link', {
      'idToken': idToken,
      'locale': locale,
    }, user: user);
    if (result['linked'] != true)
      throw FirebaseAuthException(code: 'unavailable');
    await user.reload().timeout(_timeout);
  }

  static Future<void> unlinkGoogle(User user) async {
    final result = await _request('google/unlink', {
      'locale': locale,
    }, user: user);
    if (result['unlinked'] != true)
      throw FirebaseAuthException(code: 'unavailable');
    await _endSession(user.uid);
  }

  static Future<void> forgotPassword(String email) async {
    final result = await _request('password/forgot', {
      'email': email.trim().toLowerCase(),
      'locale': locale,
    });
    if (result['sent'] != true)
      throw FirebaseAuthException(code: 'unavailable');
  }

  static Future<void> verifyEmail(String token) async {
    final result = await _request('email/verify', {'token': token});
    if (result['verified'] != true)
      throw FirebaseAuthException(code: 'expired');
  }

  static Future<void> resetPassword(String token, String password) async {
    final result = await _request('password/reset', {
      'token': token,
      'password': password,
    });
    if (result case {'updated': true, 'uid': String uid}) {
      await _endSession(uid);
      return;
    }
    throw FirebaseAuthException(code: 'unavailable');
  }

  static Future<void> changePassword(User user, String password) async {
    final result = await _request('password/change', {
      'password': password,
    }, user: user);
    if (result['updated'] != true || result['uid'] != user.uid) {
      throw FirebaseAuthException(code: 'unavailable');
    }
    await _endSession(user.uid);
  }

  static Future<void> _endSession(String uid) async {
    final sessions = NChatSessionClient.instance;
    if (sessions.owner == uid) await sessions.signOut(uid);
  }
}
