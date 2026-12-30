import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:kumaanime/core/auth/services/nova_session_key.dart';
import 'package:kumaanime/core/auth/services/session_tokens.dart';
import 'package:http/http.dart' as http;
import 'package:kumaanime/core/monetization/novaFunctions.dart';

final class RegistrationFailure implements Exception {
  const RegistrationFailure(this.code, {this.retryAfter = 0});
  final String code;
  final int retryAfter;
}

/// The proof lives on Nova for the original UID. Linking a guest must not
/// silently switch the challenge over to another Firebase account.
class RegistrationVerification {
  const RegistrationVerification();

  Future<int> send(String email, {String? session, String? envelope}) async {
    final result = await _call(
      session == null
          ? 'send'
          : envelope == null
          ? 'resend'
          : 'begin',
      email,
      session: session,
      envelope: envelope,
    );
    if (result['retryAfter'] case final int seconds when seconds > 0) {
      return seconds;
    }
    throw const RegistrationFailure('unavailable');
  }

  Future<bool> proven(String email) async =>
      (await _call('proven', email))['verified'] == true;

  Future<({String state, String? envelope, int retryAfter})> resume(
    String email,
    String session,
  ) async {
    final result = await _call('resume', email, session: session);
    final state = result['state'];
    if (state is! String ||
        !const {'missing', 'expired', 'awaiting', 'verified'}.contains(state)) {
      throw const RegistrationFailure('unavailable');
    }
    final envelope = result['envelope'];
    final delay = result['retryAfter'] ?? 0;
    if ((state == 'verified' ? envelope is! String : envelope != null) ||
        delay is! int ||
        delay < 0 ||
        delay > 3600) {
      throw const RegistrationFailure('unavailable');
    }
    return (state: state, envelope: envelope as String?, retryAfter: delay);
  }

  Future<void> verify(String email, String code, {String? session}) async {
    if (!RegExp(r'^\d{6}$').hasMatch(code))
      throw const RegistrationFailure('invalid-code');
    if ((await _call(
          'verify',
          email,
          code: code,
          session: session,
        ))['verified'] !=
        true) {
      throw const RegistrationFailure('verification-required');
    }
  }

  Future<void> confirm(String email) async {
    if ((await _call('confirm', email))['confirmed'] != true) {
      throw const RegistrationFailure('verification-required');
    }
  }

  Future<Map<String, dynamic>> _call(
    String action,
    String email, {
    String? code,
    String? session,
    String? envelope,
  }) async {
    final auth = FirebaseAuth.instance;
    final user = auth.currentUser;
    if (user == null) throw const RegistrationFailure('account-changed');
    final linking = action == 'confirm';
    final guest = user.isAnonymous;
    final target = email.trim().toLowerCase();
    void checkOwner() {
      final current = auth.currentUser;
      if (current == null ||
          current.uid != user.uid ||
          current.isAnonymous != guest ||
          (!guest && current.email?.toLowerCase() != target) ||
          (linking && guest)) {
        throw const RegistrationFailure('account-changed');
      }
    }

    const limit = Duration(seconds: 15);
    final client = http.Client();
    try {
      checkOwner();
      final token = await SessionTokens.read(
        user,
        refresh: linking,
      ).timeout(limit);
      final deviceHeaders = await NovaSessionKey.headers(user).timeout(limit);
      checkOwner();
      if (token == null || token.isEmpty)
        throw const RegistrationFailure('account-changed');
      final request = http.Request('POST', novaMemberEndpoint('registration'))
        ..followRedirects = false
        ..headers.addAll(deviceHeaders)
        ..headers[HttpHeaders.authorizationHeader] = 'Bearer $token'
        ..headers[HttpHeaders.contentTypeHeader] = 'application/json'
        ..bodyBytes = utf8.encode(
          jsonEncode({
            'owner': user.uid,
            'action': action,
            'email': target,
            if (code != null) 'code': code,
            if (session != null) 'session': session,
            if (envelope != null) 'envelope': envelope,
            if (action == 'send' || action == 'begin' || action == 'resend')
              'locale':
                  WidgetsBinding
                          .instance
                          .platformDispatcher
                          .locale
                          .languageCode ==
                      'id'
                  ? 'id'
                  : 'en',
          }),
        );
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(limit);
      checkOwner();
      final result = novaMemberResponse(response);
      if (linking && result['confirmed'] == true) {
        await user.reload().timeout(limit);
        checkOwner();
        final claims = await SessionTokens.claims(
          auth.currentUser!,
          refresh: true,
        );
        checkOwner();
        if (claims.claims?['email_verified'] != true) {
          throw const RegistrationFailure('verification-required');
        }
      }
      return result;
    } on NovaMemberException catch (error) {
      throw registrationError(error);
    } on PlatformException {
      throw const RegistrationFailure('unavailable');
    } on TimeoutException {
      throw const RegistrationFailure('network');
    } on IOException {
      throw const RegistrationFailure('network');
    } on http.ClientException {
      throw const RegistrationFailure('network');
    } on FirebaseAuthException catch (error) {
      throw RegistrationFailure(switch (error.code) {
        'network-request-failed' => 'network',
        'too-many-requests' => 'too-many-requests',
        'user-disabled' ||
        'user-not-found' ||
        'user-token-expired' => 'account-changed',
        _ => 'unavailable',
      });
    } finally {
      client.close();
    }
  }
}

RegistrationFailure registrationError(NovaMemberException error) {
  if (error.code == 'resource-exhausted') {
    final delay = switch (error.details) {
      {'retryAfter': final int seconds} => seconds.clamp(1, 3600),
      _ => 60,
    };
    return RegistrationFailure('too-many-requests', retryAfter: delay);
  }
  return RegistrationFailure(switch (error.message) {
    'invalid_email' => 'invalid-email',
    'identity_unavailable' || 'network_unavailable' => 'network',
    'invalid_code' => 'invalid-code',
    'verification_required' => 'verification-required',
    'email_already_in_use' => 'email-already-in-use',
    'expired' => 'expired',
    'registration_expired' => 'registration-expired',
    _ when error.code == 'unauthenticated' => 'account-changed',
    _ => 'unavailable',
  });
}
