import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/services.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'google_session.dart';

enum GoogleStep { signedIn, profile, verify, link, cancelled }

typedef GoogleOutcome = ({GoogleStep step, String? email});

/// Authorization grants for Drive and YouTube are never requested here.
Future<String?> pickGoogleToken({bool switching = false}) async {
  try {
    await initializeNovaGoogle();
    final sdk = GoogleSignIn.instance;
    if (!sdk.supportsAuthenticate()) throw const NovaGoogleUnavailable();
    if (switching) await sdk.signOut().timeout(const Duration(seconds: 10));
    final account = await sdk.authenticate().timeout(
      const Duration(minutes: 3),
    );
    final token = account.authentication.idToken;
    if (token == null || token.isEmpty) {
      throw FirebaseAuthException(code: 'google-unavailable');
    }
    return token;
  } on GoogleSignInException catch (error) {
    if (error.code == GoogleSignInExceptionCode.canceled ||
        error.code == GoogleSignInExceptionCode.interrupted) {
      return null;
    }
    throw FirebaseAuthException(code: 'google-unavailable');
  } on NovaGoogleUnavailable {
    throw FirebaseAuthException(code: 'google-unavailable');
  } on PlatformException {
    throw FirebaseAuthException(code: 'google-unavailable');
  } on TimeoutException {
    throw FirebaseAuthException(code: 'network-request-failed');
  }
}
